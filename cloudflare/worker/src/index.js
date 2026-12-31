import {
  SignJWT,
  importPKCS8,
  createRemoteJWKSet,
  jwtVerify,
} from 'jose';

const firebaseJwks = createRemoteJWKSet(
  new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com')
);

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json',
      'Access-Control-Allow-Origin': '*',
    },
  });
}

async function getUserId(request, env) {
  const header = request.headers.get('Authorization') || '';
  if (!header.startsWith('Bearer ')) return null;

  const token = header.slice(7);
  if (!token) return null;

  try {
    const { payload } = await jwtVerify(token, firebaseJwks, {
      issuer: `https://securetoken.google.com/${env.FIREBASE_PROJECT_ID}`,
      audience: env.FIREBASE_PROJECT_ID,
      maxTokenAge: '1h',
    });

    if (typeof payload.sub !== 'string' || payload.sub.length === 0) {
      return null;
    }

    return payload.sub;
  } catch (_) {
    return null;
  }
}
async function getGoogleAccessToken(env) {
  const account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT);
  const key = await importPKCS8(account.private_key, 'RS256');

  const assertion = await new SignJWT({
    scope: 'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging',
  })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(account.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(key);

  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });

  if (!response.ok) throw new Error('Google service authentication failed');
  return (await response.json()).access_token;
}

async function firestoreGet(env, accessToken, path) {
  const url = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${path}`;
  const response = await fetch(url, {
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error('Firestore read failed');
  return response.json();
}

function decodeValue(value) {
  if (!value || typeof value !== 'object') return undefined;
  if ('stringValue' in value) return value.stringValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return value.doubleValue;
  if ('timestampValue' in value) return value.timestampValue;
  if ('nullValue' in value) return null;
  if ('mapValue' in value) {
    return fields({ fields: value.mapValue.fields });
  }
  if ('arrayValue' in value) {
    return (value.arrayValue.values || []).map(decodeValue);
  }
  return undefined;
}

function fields(document) {
  const result = {};
  for (const [key, value] of Object.entries(document?.fields || {})) {
    result[key] = decodeValue(value);
  }
  return result;
}

async function appendDeliveredReceipt(env, accessToken, chatId, messageId, uid) {
  const url = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents:commit`;
  const document = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/chats/${encodeURIComponent(chatId)}/messages/${encodeURIComponent(messageId)}`;
  const response = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      writes: [{
        transform: {
          document,
          fieldTransforms: [{
            fieldPath: 'deliveredTo',
            appendMissingElements: {
              values: [{ stringValue: uid }],
            },
          }],
        },
      }],
    }),
  });
  if (!response.ok) throw new Error('Could not save message delivery receipt');
}

async function getTokens(env, accessToken, uid) {
  const path = `users/${encodeURIComponent(uid)}/deviceTokens`;
  const baseUrl = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${path}`;
  const tokens = [];
  let pageToken = '';

  do {
    const url = new URL(baseUrl);
    url.searchParams.set('pageSize', '1000');
    if (pageToken) url.searchParams.set('pageToken', pageToken);

    const response = await fetch(url, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });

    if (!response.ok) throw new Error('Device token lookup failed');

    const result = await response.json();

    for (const doc of result.documents || []) {
      const token = fields(doc).token;
      if (typeof token === 'string' && token.length > 0) {
        tokens.push(token);
      }
    }

    pageToken = result.nextPageToken || '';
  } while (pageToken);

  return [...new Set(tokens)];
}

async function sendFcm(env, accessToken, token, title, body, data) {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body: String(body).slice(0, 180) },
          data,
          android: {
            priority: 'HIGH',
            notification: {
              channel_id: 'friends_family_notifications',
              sound: 'default',
            },
          },
        },
      }),
    }
  );

  if (response.ok) return true;

  const error = await response.json().catch(() => ({}));
  const errorCode = error?.error?.details?.find(
    (item) => item['@type']?.includes('FcmError')
  )?.errorCode;

  return { ok: false, errorCode };
}

async function deleteInvalidToken(env, accessToken, uid, token) {
  const path = `users/${encodeURIComponent(uid)}/deviceTokens/${encodeURIComponent(token)}`;
  const url = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${path}`;

  const response = await fetch(url, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${accessToken}` },
  });

  return response.ok || response.status === 404;
}

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') {
      return new Response(null, {
        status: 204,
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Headers': 'Authorization, Content-Type',
          'Access-Control-Allow-Methods': 'POST, OPTIONS',
        },
      });
    }

    if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

    try {
      const senderId = await getUserId(request, env);
      if (!senderId) return json({ error: 'Unauthorized' }, 401);

      let event;
      try {
        event = await request.json();
      } catch (_) {
        return json({ error: 'Invalid JSON body' }, 400);
      }
      if (!event || !['message', 'call'].includes(event.type)) {
        return json({ error: 'Invalid event' }, 400);
      }

      const accessToken = await getGoogleAccessToken(env);
      let recipients = [];
      let title = '';
      let body = '';
      let data = {};

      if (event.type === 'message') {
        if (
          typeof event.chatId !== 'string' ||
          typeof event.messageId !== 'string'
        ) return json({ error: 'Invalid message reference' }, 400);

        const chat = fields(await firestoreGet(
          env, accessToken, `chats/${encodeURIComponent(event.chatId)}`
        ));
        const message = fields(await firestoreGet(
          env, accessToken,
          `chats/${encodeURIComponent(event.chatId)}/messages/${encodeURIComponent(event.messageId)}`
        ));

        if (!chat || !message || message.senderId !== senderId) {
          return json({ error: 'Message not verified' }, 403);
        }

        const memberIds = Array.isArray(chat.memberIds)
          ? chat.memberIds.filter(
              (uid) => typeof uid === 'string' && uid.length > 0
            )
          : [];

        if (!memberIds.includes(senderId)) {
          return json({ error: 'Sender is not a chat member' }, 403);
        }

        recipients = memberIds.filter((uid) => uid !== senderId);

        const senderProfile = fields(await firestoreGet(
          env, accessToken, `users/${encodeURIComponent(senderId)}`
        ));

        title = senderProfile?.displayName || 'New message';
        body = message.text || 'You received a message';
        data = { type: 'message', chatId: event.chatId };
      } else {
        if (typeof event.callId !== 'string') {
          return json({ error: 'Invalid call reference' }, 400);
        }

        const call = fields(await firestoreGet(
          env, accessToken, `calls/${encodeURIComponent(event.callId)}`
        ));

        if (
          !call ||
          call.callerId !== senderId ||
          call.status !== 'ringing' ||
          !['audio', 'video'].includes(call.type) ||
          typeof call.calleeId !== 'string' ||
          !Array.isArray(call.participantIds) ||
          !call.participantIds.includes(senderId) ||
          !call.participantIds.includes(call.calleeId) ||
          call.calleeId === senderId ||
          !call.offer ||
          typeof call.offer.sdp !== 'string' ||
          call.offer.sdp.length === 0 ||
          call.offer.type !== 'offer'
        ) return json({ error: 'Call not verified' }, 403);

        recipients = [call.calleeId];
        title = call.type === 'video' ? 'Incoming video call' : 'Incoming audio call';
        body = 'You have an incoming call';
        data = { type: 'call', callId: event.callId };
      }

      let sent = 0;

      for (const uid of [...new Set(recipients)]) {
        if (!uid || uid === senderId) continue;

        const profile = fields(await firestoreGet(
          env, accessToken, `users/${encodeURIComponent(uid)}`
        ));

        if (profile?.notificationsEnabled !== true) continue;

        const tokens = await getTokens(env, accessToken, uid);
        let messageDelivered = false;
        for (const token of tokens) {
          const result = await sendFcm(
            env, accessToken, token, title, body, data
          );

          if (result === true) {
            sent++;
            if (event.type === 'message') messageDelivered = true;
          } else if (
            result?.errorCode === 'UNREGISTERED'
          ) {
            await deleteInvalidToken(env, accessToken, uid, token);
          }
        }

        // FCM accepted at least one push for this recipient.
        // Append atomically so group-chat receipts from different recipients
        // cannot overwrite one another.
        if (messageDelivered) {
          await appendDeliveredReceipt(
            env, accessToken, event.chatId, event.messageId, uid
          );
        }
      }

      return json({ success: true, sent });
    } catch (error) {
      console.error('Notification Worker error:', error);
      return json({ error: 'Notification delivery failed' }, 500);
    }
  },
};
