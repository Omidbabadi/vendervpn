import 'package:flutter/widgets.dart';

/// Bilingual (English / Persian) strings for Settings, Routing, Diagnostics,
/// and Backup/Restore UI.
class SettingsStrings {
  const SettingsStrings._({required this.isFa});

  factory SettingsStrings.of(BuildContext context) {
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    return SettingsStrings._(isFa: isFa);
  }

  static const appVersionLabel = 'VenderVPN v1.0.0-beta.1';

  final bool isFa;

  // ─── Routing & Anti-Censorship ───
  String get routingSectionTitle =>
      isFa ? 'مسیریابی هوشمند و ضد فیلترینگ' : 'Smart Routing & Anti-Censorship';

  String get routingSectionSubtitle =>
      isFa
          ? 'ترافیک داخلی، DNS امن و عبور از محدودیت TLS'
          : 'Domestic bypass, encrypted DoH DNS & TLS fragmentation';

  String get directRoutingTitle =>
      isFa ? 'عبور مستقیم ترافیک داخلی' : 'Direct Local Routing';

  String get directRoutingOff => isFa ? 'خاموش' : 'Off';

  String get directRoutingPickerTitle =>
      isFa ? 'انتخاب کشور عبور مستقیم' : 'Direct Bypass Country';

  String get directRoutingPickerSubtitle =>
      isFa
          ? 'دامنه‌ها، بانک‌ها و IPهای کشور انتخابی بدون VPN باز می‌شوند.'
          : 'Domestic sites, banks & local IPs for the selected country bypass VPN.';

  String get directRoutingOffSubtitle =>
      isFa
          ? 'همه ترافیک از VPN عبور می‌کند (برای استثنای کشور خود انتخاب کنید)'
          : 'Bypass VPN for domestic sites, banks & local IPs';

  String directRoutingActiveSubtitle(String code) {
    final name = directCountryName(code);
    final tld = '.$code';
    return isFa
        ? 'سایت‌های $name ($tld) و IPهای داخلی مستقیم باز می‌شوند'
        : 'Bypassing $name ($tld) & local IPs';
  }

  String directCountryFlag(String code) => switch (code) {
    'ir' => '🇮🇷',
    'cn' => '🇨🇳',
    'ru' => '🇷🇺',
    'tr' => '🇹🇷',
    'ae' => '🇦🇪',
    'sa' => '🇸🇦',
    'pk' => '🇵🇰',
    'eg' => '🇪🇬',
    'by' => '🇧🇾',
    'tm' => '🇹🇲',
    'vn' => '🇻🇳',
    'id' => '🇮🇩',
    _ => '🌐',
  };

  String directCountryName(String code) => switch (code) {
    'ir' => isFa ? 'ایران' : 'Iran',
    'cn' => isFa ? 'چین' : 'China',
    'ru' => isFa ? 'روسیه' : 'Russia',
    'tr' => isFa ? 'ترکیه' : 'Turkey',
    'ae' => isFa ? 'امارات' : 'UAE',
    'sa' => isFa ? 'عربستان' : 'Saudi Arabia',
    'pk' => isFa ? 'پاکستان' : 'Pakistan',
    'eg' => isFa ? 'مصر' : 'Egypt',
    'by' => isFa ? 'بلاروس' : 'Belarus',
    'tm' => isFa ? 'ترکمنستان' : 'Turkmenistan',
    'vn' => isFa ? 'ویتنام' : 'Vietnam',
    'id' => isFa ? 'اندونزی' : 'Indonesia',
    _ => directRoutingOff,
  };

  String directCountryRuleBadge(String code) => switch (code) {
    'ir' => '.ir · geosite + geoip',
    'cn' => '.cn · geosite + geoip',
    'ru' => '.ru / .su · geosite + geoip',
    _ => '.$code · domain + geoip',
  };

  String get dnsPresetTitle =>
      isFa ? 'سرور DNS امن (DoH)' : 'Custom DNS (DoH)';

  String get dnsPresetSubtitle =>
      isFa
          ? 'مسیریابی امن درخواست‌های DNS برای سرعت و حریم خصوصی'
          : 'Encrypted DNS resolver used inside the tunnel';

  String get dnsAuto => isFa ? 'خودکار' : 'Auto';
  String get dnsCloudflare => 'Cloudflare';
  String get dnsQuad9 => 'Quad9';
  String get dnsAdguard => 'AdGuard';

  String dnsPresetDescription(String preset) {
    switch (preset) {
      case 'cloudflare':
        return isFa
            ? 'Cloudflare DoH (1.1.1.1) — سریع و کم‌تأخیر'
            : 'Cloudflare DoH (1.1.1.1) — fast global resolver';
      case 'quad9':
        return isFa
            ? 'Quad9 DoH (9.9.9.9) — محافظت در برابر دامنه‌های مخرب'
            : 'Quad9 DoH (9.9.9.9) — malware & phishing protection';
      case 'adguard':
        return isFa
            ? 'AdGuard DoH — مسدودسازی تبلیغات و ردیاب‌ها'
            : 'AdGuard DoH — blocks ads & trackers at DNS level';
      default:
        return isFa
            ? 'از تنظیمات DNS پیش‌فرض کانفیگ استفاده می‌شود'
            : 'Uses the server config’s default DNS settings';
    }
  }

  String get tlsFragmentTitle =>
      isFa ? 'تکه‌تکه‌سازی TLS (Fragment)' : 'TLS Fragment';

  String get tlsFragmentSubtitle =>
      isFa
          ? 'مقابله با اختلال DPI روی اتصالات TLS (در صورت اتصال عادی خاموش بماند)'
          : 'Anti-censorship split for TLS (keep off if already connecting)';

  String get tlsFragmentPresetTcpSafe => 'TCP 1-3';
  String get tlsFragmentPresetTlsSmall => 'TLS 10-20';
  String get tlsFragmentPresetTlsMedium => 'TLS 100-200';
  String get tlsFragmentPresetCustom => isFa ? 'سفارشی' : 'Custom';

  String tlsFragmentPresetDescription(
    String preset, {
    required String packets,
    required String length,
    required String interval,
  }) {
    switch (preset) {
      case 'tlshello_small':
        return isFa
            ? 'شکستن رکورد TLS (tlshello · 10-20B · 10-20ms) — برای DPI شدید'
            : 'Small TLS Hello split (tlshello · 10-20B · 10-20ms) — strict DPI';
      case 'tlshello_medium':
        return isFa
            ? 'شکستن متوسط TLS (tlshello · 100-200B · 10-20ms)'
            : 'Medium TLS Hello split (tlshello · 100-200B · 10-20ms)';
      case 'custom':
        return isFa
            ? 'تنظیم دستی: packets=$packets · length=$length · interval=$interval'
            : 'Custom: packets=$packets · length=$length · interval=$interval';
      default:
        return isFa
            ? 'شکستن لایه TCP (1-3 · 10-20B · 10-20ms) — سازگار با Cloudflare'
            : 'TCP-layer split (1-3 · 10-20B · 10-20ms) — Cloudflare safe';
    }
  }

  String get tlsFragmentEditCustom =>
      isFa ? 'ویرایش مقادیر سفارشی' : 'Edit Custom Values';
  String get tlsFragmentDialogTitle =>
      isFa ? 'تنظیم دستی Fragment' : 'Custom Fragment Settings';
  String get tlsFragmentPacketsLabel =>
      isFa ? 'پکت‌ها (مثلاً 1-3 یا tlshello)' : 'Packets (e.g. 1-3 or tlshello)';
  String get tlsFragmentLengthLabel =>
      isFa ? 'طول بایت (مثلاً 10-20)' : 'Length bytes (e.g. 10-20)';
  String get tlsFragmentIntervalLabel =>
      isFa ? 'فاصله میلی‌ثانیه (مثلاً 10-20)' : 'Interval ms (e.g. 10-20)';
  String get actionSave => isFa ? 'ذخیره' : 'Save';
  String get actionCancel => isFa ? 'انصراف' : 'Cancel';

  // ─── Tools Section ───
  String get toolsSectionTitle =>
      isFa ? 'ابزارها و عیب‌یابی' : 'Tools & Diagnostics';

  String get cdnScannerTitle =>
      isFa ? 'اسکنر IP تمیز CDN' : 'CDN Clean IP Scanner';

  String get cdnScannerSubtitle =>
      isFa
          ? 'یافتن سریع‌ترین IP تمیز Cloudflare برای نودهای ابری و محلی'
          : 'Find & apply fastest clean Cloudflare IPs for cloud & local nodes';

  String get diagnosticsTitle =>
      isFa ? 'عیب‌یابی شبکه' : 'Network Diagnostics';

  String get diagnosticsSubtitle =>
      isFa
          ? 'بررسی سریع DNS، سرورهای وندر، Cloudflare و تونل VPN'
          : '1-tap check for DNS, Vender servers, Cloudflare & VPN tunnel';

  String get backupRestoreTitle =>
      isFa ? 'پشتیبان‌گیری و بازیابی' : 'Backup & Restore';

  String get backupRestoreSubtitle =>
      isFa
          ? 'ذخیره یا بازیابی سرورهای محلی، اشتراک‌ها و تنظیمات مسیریابی'
          : 'Export or import local configs, subscriptions & routing';

  // ─── Diagnostics Sheet ───
  String get diagChecking => isFa ? 'در حال بررسی...' : 'Checking...';
  String get diagRunAgain => isFa ? 'بررسی مجدد' : 'Run Again';
  String get diagStatusOk => isFa ? 'سالم' : 'OK';
  String get diagStatusFail => isFa ? 'خطا' : 'Failed';
  String get diagStatusIdle => isFa ? 'متصل نیست' : 'Idle';

  String get diagDnsTitle => isFa ? 'وضوح DNS' : 'DNS Resolution';
  String get diagDnsHint =>
      isFa
          ? 'اینترنت را بررسی کنید یا DNS را روی Cloudflare یا Quad9 بگذارید.'
          : 'Check internet connectivity or switch DNS to Cloudflare / Quad9.';

  String get diagBackendTitle =>
      isFa ? 'دسترسی به سرورهای وندر' : 'Vender Servers';
  String get diagBackendNotConfigured =>
      isFa
          ? 'آدرس سرورهای وندر تنظیم نشده است'
          : 'Vender servers endpoint not configured';
  String get diagBackendHint =>
      isFa
          ? 'سرورهای وندر در دسترس نیستند — TLS Fragment را فعال کنید یا از نود محلی استفاده کنید.'
          : 'Vender servers unreachable — try enabling TLS Fragment or a local node.';

  String get diagCloudflareTitle =>
      isFa ? 'اتصال به لبه Cloudflare' : 'Cloudflare Edge (443)';
  String get diagCloudflareHint =>
      isFa
          ? 'ممکن است اپراتور Cloudflare را محدود کرده باشد — TLS Fragment را روشن کنید.'
          : 'ISP may be throttling Cloudflare — enable TLS Fragment.';

  String get diagTunnelTitle => isFa ? 'وضعیت تونل VPN' : 'VPN Tunnel Status';
  String get diagTunnelConnecting =>
      isFa ? 'در حال برقراری اتصال...' : 'Connecting...';
  String get diagTunnelDisconnected =>
      isFa
          ? 'تونل غیرفعال است — برای رمزنگاری ترافیک به یک سرور متصل شوید.'
          : 'Disconnected — connect to a node to tunnel traffic.';
  String get diagTunnelConnectedNoIp =>
      isFa ? 'متصل — در حال دریافت IP خروجی' : 'Connected — resolving exit IP';

  // ─── Backup & Restore Sheet ───
  String get backupDescription =>
      isFa
          ? 'یک فایل JSON استاندارد (نسخه ۱) از کانفیگ‌های محلی، لینک‌های اشتراک و تنظیمات مسیریابی در کلیپ‌بورد کپی می‌شود و در هر دستگاهی قابل بازیابی است.'
          : 'Copies a versioned JSON backup (v1) of your local configs, subscriptions, and routing preferences to the clipboard so you can restore them anytime.';

  String get backupExportBtn =>
      isFa ? 'کپی پشتیبان در کلیپ‌بورد' : 'Export Backup to Clipboard';

  String get backupImportBtn =>
      isFa ? 'بازیابی از کلیپ‌بورد' : 'Restore from Clipboard';

  String backupSummaryCounts(int configs, int subs) =>
      isFa
          ? '$configs کانفیگ محلی • $subs اشتراک'
          : '$configs local configs • $subs subscriptions';

  String get backupCopiedTitle =>
      isFa ? 'پشتیبان کپی شد' : 'Backup Copied';

  String backupCopiedMsg(int configs, int subs) =>
      isFa
          ? '$configs کانفیگ، $subs اشتراک و تنظیمات مسیریابی در کلیپ‌بورد ذخیره شد.'
          : 'Copied $configs configs, $subs subscriptions & routing settings.';

  String get backupRestoredTitle =>
      isFa ? 'بازیابی موفق' : 'Backup Restored';

  String backupRestoredMsg(int configs, int subs, bool routingApplied) {
    if (isFa) {
      final routingText = routingApplied ? ' و تنظیمات مسیریابی' : '';
      return '$configs کانفیگ، $subs اشتراک$routingText بازیابی شد.';
    }
    final routingText = routingApplied ? ' & routing preferences' : '';
    return 'Restored $configs configs, $subs subscriptions$routingText.';
  }

  String get backupErrorTitle =>
      isFa ? 'خطا در بازیابی' : 'Restore Failed';

  String get backupClipboardEmpty =>
      isFa
          ? 'کلیپ‌بورد خالی است. ابتدا متن JSON پشتیبان را کپی کنید.'
          : 'Clipboard is empty. Copy a VenderVPN JSON backup first.';

  String get backupInvalidJson =>
      isFa
          ? 'متن کلیپ‌بورد یک JSON معتبر پشتیبان VenderVPN نیست.'
          : 'Clipboard does not contain valid VenderVPN backup JSON.';

  String get backupUnsupportedVersion =>
      isFa
          ? 'نسخه این فایل پشتیبان پشتیبانی نمی‌شود.'
          : 'Unsupported backup schema version.';

  String get backupNothingToRestore =>
      isFa
          ? 'هیچ کانفیگ، اشتراک یا تنظیماتی در این پشتیبان یافت نشد.'
          : 'No valid configs, subscriptions, or settings found in backup.';

  // ─── Privacy Policy ───
  String get privacyPolicyTitle => isFa ? 'حریم خصوصی' : 'Privacy Policy';

  String get privacyPolicyBody =>
      isFa
          ? 'وندر وی‌پی‌ان تاریخچه مرور، درخواست‌های DNS یا محتوای ترافیک شبکه شما را ذخیره نمی‌کند. برای مدیریت سهمیه روزانه سرورهای ابری فقط یک شناسه ناشناس و هش دستگاه ذخیره می‌شود و تبلیغات گوگل AdMob با رضایت کاربر (UMP) نمایش داده می‌شوند.'
          : 'VenderVPN does not log your browsing history, DNS queries, or network traffic content. To enforce daily cloud data allowances, only an anonymous account ID and salted device hash are stored. Ads are served via Google AdMob with user consent (UMP).';
}
