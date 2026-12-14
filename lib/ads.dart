import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:path_provider/path_provider.dart';

// ---------------------------------------------------------------------
//  AD SETTINGS
//  kUseTestAds = true  -> Google test ads (safe while developing)
//  When your AdMob account is ready: set it to false and put your real
//  banner / interstitial ad unit ids below.
// ---------------------------------------------------------------------
const bool kUseTestAds = true;

const String _realBannerId = 'ca-app-pub-0000000000000000/0000000000';
const String _realInterstitialId = 'ca-app-pub-0000000000000000/0000000000';

const String kBannerId =
    kUseTestAds ? 'ca-app-pub-3940256099942544/6300978111' : _realBannerId;
const String kInterstitialId = kUseTestAds
    ? 'ca-app-pub-3940256099942544/1033173712'
    : _realInterstitialId;

class AdManager {
  static bool _inited = false;
  static InterstitialAd? _interstitial;
  static String? _lastPath;

  static Future<void> init() async {
    if (_inited) return;
    _inited = true;
    try {
      await MobileAds.instance.initialize();
      _loadInterstitial();
    } catch (_) {}
  }

  static void _loadInterstitial() {
    try {
      InterstitialAd.load(
        adUnitId: kInterstitialId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitial = ad;
          },
          onAdFailedToLoad: (err) {
            _interstitial = null;
          },
        ),
      );
    } catch (_) {}
  }

  // Called once for every finished conversion.
  // 1st conversion = no ad, 2nd = video ad, 3rd = no ad, 4th = video ad ...
  static void conversionDone(String path) {
    if (path == _lastPath) return;
    _lastPath = path;
    WidgetsBinding.instance.addPostFrameCallback((_) => _handle());
  }

  static Future<void> _handle() async {
    try {
      final n = await _bump();
      if (n % 2 != 0) return;
      final ad = _interstitial;
      if (ad == null) {
        _loadInterstitial();
        return;
      }
      _interstitial = null;
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (a) {
          a.dispose();
          _loadInterstitial();
        },
        onAdFailedToShowFullScreenContent: (a, e) {
          a.dispose();
          _loadInterstitial();
        },
      );
      ad.show();
    } catch (_) {}
  }

  static Future<int> _bump() async {
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/ad_count.txt');
    var n = 0;
    if (await f.exists()) {
      n = int.tryParse((await f.readAsString()).trim()) ?? 0;
    }
    n++;
    await f.writeAsString('$n');
    return n;
  }
}

// Small banner shown at the bottom of every screen
class BannerAdBox extends StatefulWidget {
  const BannerAdBox({super.key});

  @override
  State<BannerAdBox> createState() => _BannerAdBoxState();
}

class _BannerAdBoxState extends State<BannerAdBox> {
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    AdManager.init();
    _load();
  }

  void _load() {
    try {
      final ad = BannerAd(
        adUnitId: kBannerId,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (a) {
            if (mounted) setState(() => _loaded = true);
          },
          onAdFailedToLoad: (a, err) {
            a.dispose();
            if (mounted) {
              setState(() {
                _ad = null;
                _loaded = false;
              });
            }
          },
        ),
      );
      _ad = ad;
      ad.load();
    } catch (_) {}
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null || !_loaded) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: SizedBox(
        width: ad.size.width.toDouble(),
        height: ad.size.height.toDouble(),
        child: AdWidget(ad: ad),
      ),
    );
  }
}
