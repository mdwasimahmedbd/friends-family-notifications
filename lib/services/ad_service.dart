import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdService {
  AdService._();

  static const String bannerAdUnitId =
      'ca-app-pub-3685569135745171/5825058078';
  static const String nativeAdUnitId =
      'ca-app-pub-3685569135745171/8676105201';
  static const String interstitialAdUnitId =
      'ca-app-pub-3685569135745171/9719180406';

  static InterstitialAd? _interstitialAd;
  static bool _loading = false;

  static Future<void> initialize() async {
    await MobileAds.instance.initialize();
    loadInterstitial();
  }

  static void loadInterstitial() {
    if (_loading || _interstitialAd != null) return;
    _loading = true;

    InterstitialAd.load(
      adUnitId: interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _loading = false;
          _interstitialAd = ad;
        },
        onAdFailedToLoad: (error) {
          _loading = false;
          _interstitialAd = null;
        },
      ),
    );
  }

  static void showInterstitial({required Function onComplete}) {
    final ad = _interstitialAd;
    if (ad == null) {
      loadInterstitial();
      onComplete();
      return;
    }

    _interstitialAd = null;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        loadInterstitial();
        onComplete();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        loadInterstitial();
        onComplete();
      },
    );
    ad.show();
  }
}
