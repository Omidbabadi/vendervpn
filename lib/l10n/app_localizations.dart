import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fa.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fa'),
  ];

  /// The current Language
  ///
  /// In en, this message translates to:
  /// **'Change Language'**
  String get language;

  /// Change current Language
  ///
  /// In en, this message translates to:
  /// **'Please Choose Your Preferred Language'**
  String get change_language_title;

  /// Confirm
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// Change current Language
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// Vpn Permission Denied
  ///
  /// In en, this message translates to:
  /// **'Permission Denied'**
  String get permission;

  /// Start VPN Service
  ///
  /// In en, this message translates to:
  /// **'CONNECT'**
  String get connect;

  /// Get Ping Of The Selected Config
  ///
  /// In en, this message translates to:
  /// **'Server Delay'**
  String get serverdelay;

  /// Wait Until Server Delay Completed
  ///
  /// In en, this message translates to:
  /// **'Wait...'**
  String get wait;

  /// Import Configs From Clipboard
  ///
  /// In en, this message translates to:
  /// **'Import from clipboard'**
  String get import_from_clipboard;

  /// Import Configs From Qrcode
  ///
  /// In en, this message translates to:
  /// **'Import from qrcode'**
  String get import_from_qrcode;

  /// Show Connection State
  ///
  /// In en, this message translates to:
  /// **'VPN Status :'**
  String get vpnstatus;

  /// Connection State Connected
  ///
  /// In en, this message translates to:
  /// **'CONNECTED'**
  String get vpnstatus_connect;

  /// Connection State Not Connected
  ///
  /// In en, this message translates to:
  /// **'NOT CONNECTED'**
  String get vpnstatus_not_connect;

  /// Show Connection Details
  ///
  /// In en, this message translates to:
  /// **'Traffic Information :'**
  String get traffic_information;

  /// Show Connection Speed
  ///
  /// In en, this message translates to:
  /// **'Speed :'**
  String get speed;

  /// Show Connection Usage
  ///
  /// In en, this message translates to:
  /// **'Traffic :'**
  String get traffic;

  /// Show Connection Usage
  ///
  /// In en, this message translates to:
  /// **'Actions :'**
  String get actions;

  /// Stop VPN Service
  ///
  /// In en, this message translates to:
  /// **'DISCONNECT'**
  String get disconnect;

  /// Ping Title
  ///
  /// In en, this message translates to:
  /// **'ping'**
  String get ping;

  /// Error Title
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get error;

  /// Successful Title
  ///
  /// In en, this message translates to:
  /// **'Successful'**
  String get succesful;

  /// content for delete a config
  ///
  /// In en, this message translates to:
  /// **'Config Will Remove Permanently, Are You Sure ?'**
  String get delete_config_content;

  /// delete
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// cant delete selected config
  ///
  /// In en, this message translates to:
  /// **'Could not delete this config'**
  String get delete_selected_config;

  /// remove config
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get remove;

  /// import configs from subs
  ///
  /// In en, this message translates to:
  /// **'Subscription Imported'**
  String get import_sub;

  /// imported configs from subs successful
  ///
  /// In en, this message translates to:
  /// **'Import From Subscription '**
  String get import_sub_link;

  /// import configs from subs successful
  ///
  /// In en, this message translates to:
  /// **'Subscription Group Settings '**
  String get subscription_settings;

  /// There is No Subscription Link
  ///
  /// In en, this message translates to:
  /// **'Nothing to show '**
  String get no_subscription_found;

  /// Update Subscriptions
  ///
  /// In en, this message translates to:
  /// **'Update Subscriptions'**
  String get update_subscription;

  /// Server Issue
  ///
  /// In en, this message translates to:
  /// **'Server Issue'**
  String get server_issue;

  /// get servers from backend
  ///
  /// In en, this message translates to:
  /// **'fetch servers'**
  String get get_servers;

  /// numbers of server from server
  ///
  /// In en, this message translates to:
  /// **'Servers Found'**
  String get founded_servers;

  /// toggle dark/light theme
  ///
  /// In en, this message translates to:
  /// **'Toggle theme'**
  String get change_theme;

  /// next button
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// click on connect button without selecting a config
  ///
  /// In en, this message translates to:
  /// **'Please Select A Config First'**
  String get select_config;

  /// text for loading state title
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get loading_title;

  /// text for loading state content
  ///
  /// In en, this message translates to:
  /// **'Please Wait a Moment'**
  String get loading_content;

  /// Connecting status text
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get connecting;

  /// Idle status text
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get idle;

  /// Error when configs fail to load
  ///
  /// In en, this message translates to:
  /// **'Failed To Load Configs'**
  String get failed_to_load_configs;

  /// Server label
  ///
  /// In en, this message translates to:
  /// **'Server: '**
  String get server;

  /// IP label
  ///
  /// In en, this message translates to:
  /// **'IP: '**
  String get ip_label;

  /// Retry button label
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @nav_home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get nav_home;

  /// No description provided for @nav_nodes.
  ///
  /// In en, this message translates to:
  /// **'Nodes'**
  String get nav_nodes;

  /// No description provided for @nav_settings.
  ///
  /// In en, this message translates to:
  /// **'Setting'**
  String get nav_settings;

  /// No description provided for @session_duration.
  ///
  /// In en, this message translates to:
  /// **'Session Duration'**
  String get session_duration;

  /// No description provided for @node_latency_ms.
  ///
  /// In en, this message translates to:
  /// **'Node Latency (ms)'**
  String get node_latency_ms;

  /// No description provided for @available_nodes.
  ///
  /// In en, this message translates to:
  /// **'Available Nodes'**
  String get available_nodes;

  /// No description provided for @resolving_vpn_location.
  ///
  /// In en, this message translates to:
  /// **'Resolving VPN Location...'**
  String get resolving_vpn_location;

  /// No description provided for @connected_tunnel.
  ///
  /// In en, this message translates to:
  /// **'Connected Tunnel'**
  String get connected_tunnel;

  /// No description provided for @your_location_prefix.
  ///
  /// In en, this message translates to:
  /// **'Your Location'**
  String get your_location_prefix;

  /// No description provided for @detecting_location.
  ///
  /// In en, this message translates to:
  /// **'Detecting Location...'**
  String get detecting_location;

  /// No description provided for @connected_ip_label.
  ///
  /// In en, this message translates to:
  /// **'Connected IP'**
  String get connected_ip_label;

  /// No description provided for @resolving_endpoint.
  ///
  /// In en, this message translates to:
  /// **'Resolving endpoint...'**
  String get resolving_endpoint;

  /// No description provided for @your_ip_label.
  ///
  /// In en, this message translates to:
  /// **'Your IP'**
  String get your_ip_label;

  /// No description provided for @resolving.
  ///
  /// In en, this message translates to:
  /// **'Resolving...'**
  String get resolving;

  /// No description provided for @unknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get unknown;

  /// No description provided for @real_ip_label.
  ///
  /// In en, this message translates to:
  /// **'Real'**
  String get real_ip_label;

  /// No description provided for @connected_route_label.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connected_route_label;

  /// No description provided for @target_node_label.
  ///
  /// In en, this message translates to:
  /// **'Target Node'**
  String get target_node_label;

  /// No description provided for @none_label.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get none_label;

  /// No description provided for @switch_node.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get switch_node;

  /// No description provided for @vpn_state_badge.
  ///
  /// In en, this message translates to:
  /// **'VPN State'**
  String get vpn_state_badge;

  /// No description provided for @establishing_tunnel.
  ///
  /// In en, this message translates to:
  /// **'Establishing Tunnel...'**
  String get establishing_tunnel;

  /// No description provided for @stay_until_ad_loads.
  ///
  /// In en, this message translates to:
  /// **'Please stay on this screen until the ad loads'**
  String get stay_until_ad_loads;

  /// No description provided for @local_nodes_btn.
  ///
  /// In en, this message translates to:
  /// **'Local Nodes'**
  String get local_nodes_btn;

  /// No description provided for @continue_to_home.
  ///
  /// In en, this message translates to:
  /// **'Continue to Home'**
  String get continue_to_home;

  /// No description provided for @preferences_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get preferences_subtitle;

  /// No description provided for @settings_title.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings_title;

  /// No description provided for @theme_appearance.
  ///
  /// In en, this message translates to:
  /// **'Theme Appearance'**
  String get theme_appearance;

  /// No description provided for @theme_light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get theme_light;

  /// No description provided for @theme_dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get theme_dark;

  /// No description provided for @theme_system.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get theme_system;

  /// No description provided for @app_language.
  ///
  /// In en, this message translates to:
  /// **'App Language'**
  String get app_language;

  /// No description provided for @tunnel_endpoints_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Tunnel Endpoints'**
  String get tunnel_endpoints_subtitle;

  /// No description provided for @nodes_title.
  ///
  /// In en, this message translates to:
  /// **'Nodes'**
  String get nodes_title;

  /// No description provided for @ping_all.
  ///
  /// In en, this message translates to:
  /// **'Ping All'**
  String get ping_all;

  /// No description provided for @cloud_nodes_tab.
  ///
  /// In en, this message translates to:
  /// **'Cloud Nodes'**
  String get cloud_nodes_tab;

  /// No description provided for @local_nodes_tab.
  ///
  /// In en, this message translates to:
  /// **'Local Nodes'**
  String get local_nodes_tab;

  /// No description provided for @clipboard_action.
  ///
  /// In en, this message translates to:
  /// **'Clipboard'**
  String get clipboard_action;

  /// No description provided for @qr_code_action.
  ///
  /// In en, this message translates to:
  /// **'QR Code'**
  String get qr_code_action;

  /// No description provided for @sub_url_action.
  ///
  /// In en, this message translates to:
  /// **'Sub URL'**
  String get sub_url_action;

  /// No description provided for @no_cloud_nodes.
  ///
  /// In en, this message translates to:
  /// **'No cloud nodes synced yet'**
  String get no_cloud_nodes;

  /// No description provided for @no_local_nodes.
  ///
  /// In en, this message translates to:
  /// **'No local nodes imported yet'**
  String get no_local_nodes;

  /// No description provided for @no_cloud_nodes_hint.
  ///
  /// In en, this message translates to:
  /// **'Tap the sync icon above to fetch Appwrite nodes'**
  String get no_cloud_nodes_hint;

  /// No description provided for @no_local_nodes_hint.
  ///
  /// In en, this message translates to:
  /// **'Import from Clipboard, QR Code, or Subscription URL'**
  String get no_local_nodes_hint;

  /// No description provided for @clipboard_empty_title.
  ///
  /// In en, this message translates to:
  /// **'Clipboard Empty'**
  String get clipboard_empty_title;

  /// No description provided for @clipboard_empty_msg.
  ///
  /// In en, this message translates to:
  /// **'Copy a V2Ray link or subscription URL first.'**
  String get clipboard_empty_msg;

  /// No description provided for @nodes_imported_title.
  ///
  /// In en, this message translates to:
  /// **'Nodes Imported'**
  String get nodes_imported_title;

  /// No description provided for @nodes_imported_msg.
  ///
  /// In en, this message translates to:
  /// **'Added V2Ray node(s) from clipboard.'**
  String get nodes_imported_msg;

  /// No description provided for @invalid_format_title.
  ///
  /// In en, this message translates to:
  /// **'Invalid Format'**
  String get invalid_format_title;

  /// No description provided for @invalid_format_msg.
  ///
  /// In en, this message translates to:
  /// **'No valid vmess://, vless://, trojan://, ss://, or hy2:// links found.'**
  String get invalid_format_msg;

  /// No description provided for @import_failed_title.
  ///
  /// In en, this message translates to:
  /// **'Import Failed'**
  String get import_failed_title;

  /// No description provided for @add_subscription_url.
  ///
  /// In en, this message translates to:
  /// **'Add Subscription URL'**
  String get add_subscription_url;

  /// No description provided for @auto_syncs_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-syncs V2Ray configs on your chosen schedule'**
  String get auto_syncs_subtitle;

  /// No description provided for @subscription_name_label.
  ///
  /// In en, this message translates to:
  /// **'Subscription Name'**
  String get subscription_name_label;

  /// No description provided for @subscription_name_hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Premium EU Nodes'**
  String get subscription_name_hint;

  /// No description provided for @subscription_url_label.
  ///
  /// In en, this message translates to:
  /// **'Subscription URL'**
  String get subscription_url_label;

  /// No description provided for @auto_update_interval.
  ///
  /// In en, this message translates to:
  /// **'Auto-Update Interval'**
  String get auto_update_interval;

  /// No description provided for @manual_interval.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get manual_interval;

  /// No description provided for @every_n_hours.
  ///
  /// In en, this message translates to:
  /// **'Every'**
  String get every_n_hours;

  /// No description provided for @save_and_fetch_configs.
  ///
  /// In en, this message translates to:
  /// **'Save & Fetch Configs'**
  String get save_and_fetch_configs;

  /// No description provided for @subscription_synced_title.
  ///
  /// In en, this message translates to:
  /// **'Subscription Synced'**
  String get subscription_synced_title;

  /// No description provided for @no_nodes_found_title.
  ///
  /// In en, this message translates to:
  /// **'No Nodes Found'**
  String get no_nodes_found_title;

  /// No description provided for @no_nodes_found_msg.
  ///
  /// In en, this message translates to:
  /// **'Could not parse any V2Ray nodes from that URL.'**
  String get no_nodes_found_msg;

  /// No description provided for @subscription_error_title.
  ///
  /// In en, this message translates to:
  /// **'Subscription Error'**
  String get subscription_error_title;

  /// No description provided for @qr_node_added_title.
  ///
  /// In en, this message translates to:
  /// **'QR Node Added'**
  String get qr_node_added_title;

  /// No description provided for @qr_node_added_msg.
  ///
  /// In en, this message translates to:
  /// **'Scanned & imported V2Ray node(s) into Local Nodes.'**
  String get qr_node_added_msg;

  /// No description provided for @invalid_qr_title.
  ///
  /// In en, this message translates to:
  /// **'Invalid QR Code'**
  String get invalid_qr_title;

  /// No description provided for @invalid_qr_msg.
  ///
  /// In en, this message translates to:
  /// **'Scanned QR code did not contain a valid V2Ray URI or subscription.'**
  String get invalid_qr_msg;

  /// No description provided for @qr_scan_error_title.
  ///
  /// In en, this message translates to:
  /// **'QR Scan Error'**
  String get qr_scan_error_title;

  /// No description provided for @scan_v2ray_qr_title.
  ///
  /// In en, this message translates to:
  /// **'Scan V2Ray QR Code'**
  String get scan_v2ray_qr_title;

  /// No description provided for @scan_v2ray_qr_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Point camera at a vmess, vless, trojan, ss, or sub QR'**
  String get scan_v2ray_qr_subtitle;

  /// No description provided for @direct_imports.
  ///
  /// In en, this message translates to:
  /// **'Direct Imports'**
  String get direct_imports;

  /// No description provided for @subscription_updated_title.
  ///
  /// In en, this message translates to:
  /// **'Subscription Updated'**
  String get subscription_updated_title;

  /// No description provided for @sync_failed_title.
  ///
  /// In en, this message translates to:
  /// **'Sync Failed'**
  String get sync_failed_title;

  /// No description provided for @subscription_removed_title.
  ///
  /// In en, this message translates to:
  /// **'Subscription Removed'**
  String get subscription_removed_title;

  /// No description provided for @no_nodes_in_sub.
  ///
  /// In en, this message translates to:
  /// **'No nodes in this subscription. Tap refresh to sync.'**
  String get no_nodes_in_sub;

  /// No description provided for @tunnel_active_title.
  ///
  /// In en, this message translates to:
  /// **'Tunnel Active'**
  String get tunnel_active_title;

  /// No description provided for @tunnel_active_msg.
  ///
  /// In en, this message translates to:
  /// **'Disconnect current session before switching nodes.'**
  String get tunnel_active_msg;

  /// No description provided for @fastest_server.
  ///
  /// In en, this message translates to:
  /// **'Fastest Server'**
  String get fastest_server;

  /// No description provided for @fastest_server_desc.
  ///
  /// In en, this message translates to:
  /// **'Automatically test and connect to the lowest latency node'**
  String get fastest_server_desc;

  /// No description provided for @finding_fastest_server.
  ///
  /// In en, this message translates to:
  /// **'Finding fastest server...'**
  String get finding_fastest_server;

  /// No description provided for @fastest_server_connected.
  ///
  /// In en, this message translates to:
  /// **'Already connected to the fastest server'**
  String get fastest_server_connected;

  /// No description provided for @no_reachable_servers.
  ///
  /// In en, this message translates to:
  /// **'No reachable cloud servers found. Please check your network.'**
  String get no_reachable_servers;

  /// No description provided for @auto_connect.
  ///
  /// In en, this message translates to:
  /// **'Auto Connect'**
  String get auto_connect;

  /// No description provided for @fastest_server_found_title.
  ///
  /// In en, this message translates to:
  /// **'Fastest Server Found'**
  String get fastest_server_found_title;

  /// No description provided for @fastest_badge.
  ///
  /// In en, this message translates to:
  /// **'FASTEST'**
  String get fastest_badge;

  /// No description provided for @unlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get unlimited;

  /// No description provided for @expired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get expired;

  /// No description provided for @days_left.
  ///
  /// In en, this message translates to:
  /// **'d left'**
  String get days_left;

  /// No description provided for @hours_left.
  ///
  /// In en, this message translates to:
  /// **'h left'**
  String get hours_left;

  /// No description provided for @never_expires.
  ///
  /// In en, this message translates to:
  /// **'No Expiry'**
  String get never_expires;

  /// No description provided for @used_label.
  ///
  /// In en, this message translates to:
  /// **'Used'**
  String get used_label;

  /// No description provided for @per_app_proxy_title.
  ///
  /// In en, this message translates to:
  /// **'Per-App Proxy'**
  String get per_app_proxy_title;

  /// No description provided for @per_app_proxy_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Control which apps route through the VPN tunnel'**
  String get per_app_proxy_subtitle;

  /// No description provided for @per_app_mode_proxy.
  ///
  /// In en, this message translates to:
  /// **'Per-App Proxy'**
  String get per_app_mode_proxy;

  /// No description provided for @per_app_mode_bypass.
  ///
  /// In en, this message translates to:
  /// **'Bypass Mode'**
  String get per_app_mode_bypass;

  /// No description provided for @per_app_mode_proxy_desc.
  ///
  /// In en, this message translates to:
  /// **'Only selected apps will use the VPN tunnel'**
  String get per_app_mode_proxy_desc;

  /// No description provided for @per_app_mode_bypass_desc.
  ///
  /// In en, this message translates to:
  /// **'Selected apps will not use the VPN tunnel'**
  String get per_app_mode_bypass_desc;

  /// No description provided for @manage_apps.
  ///
  /// In en, this message translates to:
  /// **'Select Apps'**
  String get manage_apps;

  /// No description provided for @selected_apps_count.
  ///
  /// In en, this message translates to:
  /// **'selected'**
  String get selected_apps_count;

  /// No description provided for @search_apps_hint.
  ///
  /// In en, this message translates to:
  /// **'Search app name or package...'**
  String get search_apps_hint;

  /// No description provided for @show_system_apps.
  ///
  /// In en, this message translates to:
  /// **'System Apps'**
  String get show_system_apps;

  /// No description provided for @clear_selection.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear_selection;

  /// No description provided for @no_apps_found.
  ///
  /// In en, this message translates to:
  /// **'No matching apps found'**
  String get no_apps_found;

  /// No description provided for @loading_apps.
  ///
  /// In en, this message translates to:
  /// **'Loading installed apps...'**
  String get loading_apps;

  /// No description provided for @reconnect_to_apply.
  ///
  /// In en, this message translates to:
  /// **'Reconnect VPN to apply per-app proxy changes'**
  String get reconnect_to_apply;

  /// No description provided for @connection_mode_title.
  ///
  /// In en, this message translates to:
  /// **'Connection Mode'**
  String get connection_mode_title;

  /// No description provided for @connection_mode_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose between system-wide VPN tunnel or local proxy'**
  String get connection_mode_subtitle;

  /// No description provided for @vpn_mode_label.
  ///
  /// In en, this message translates to:
  /// **'VPN Mode'**
  String get vpn_mode_label;

  /// No description provided for @proxy_mode_label.
  ///
  /// In en, this message translates to:
  /// **'Proxy Mode'**
  String get proxy_mode_label;

  /// No description provided for @vpn_mode_desc.
  ///
  /// In en, this message translates to:
  /// **'Routes device traffic through a system-wide TUN interface'**
  String get vpn_mode_desc;

  /// No description provided for @proxy_mode_desc.
  ///
  /// In en, this message translates to:
  /// **'Runs local SOCKS5 (127.0.0.1:10807) & HTTP (127.0.0.1:10809) proxy only'**
  String get proxy_mode_desc;

  /// No description provided for @quota_sheet_title.
  ///
  /// In en, this message translates to:
  /// **'Today\'s free data is used up'**
  String get quota_sheet_title;

  /// No description provided for @quota_sheet_used.
  ///
  /// In en, this message translates to:
  /// **'You used {used} of {limit} on cloud nodes today.'**
  String quota_sheet_used(String used, String limit);

  /// No description provided for @quota_sheet_pitch.
  ///
  /// In en, this message translates to:
  /// **'Stay connected: one short ad gives you {reward} more right now, free.'**
  String quota_sheet_pitch(String reward);

  /// No description provided for @quota_sheet_pitch_no_amount.
  ///
  /// In en, this message translates to:
  /// **'Stay connected: one short ad gives you more free data right now.'**
  String get quota_sheet_pitch_no_amount;

  /// No description provided for @quota_sheet_no_bonus.
  ///
  /// In en, this message translates to:
  /// **'You\'ve collected all of today\'s ad bonuses.'**
  String get quota_sheet_no_bonus;

  /// No description provided for @quota_sheet_watch_ad.
  ///
  /// In en, this message translates to:
  /// **'Watch ad · Get {reward} free'**
  String quota_sheet_watch_ad(String reward);

  /// No description provided for @quota_sheet_watch_ad_no_amount.
  ///
  /// In en, this message translates to:
  /// **'Watch ad · Get free data'**
  String get quota_sheet_watch_ad_no_amount;

  /// No description provided for @quota_sheet_decline.
  ///
  /// In en, this message translates to:
  /// **'No thanks, I\'ll wait until tomorrow'**
  String get quota_sheet_decline;

  /// No description provided for @quota_sheet_close.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get quota_sheet_close;

  /// No description provided for @quota_sheet_resets.
  ///
  /// In en, this message translates to:
  /// **'Free data resets every day at midnight (Tehran time).'**
  String get quota_sheet_resets;

  /// No description provided for @quota_meter_title.
  ///
  /// In en, this message translates to:
  /// **'Free cloud data'**
  String get quota_meter_title;

  /// No description provided for @quota_meter_used_up.
  ///
  /// In en, this message translates to:
  /// **'Used up for today'**
  String get quota_meter_used_up;

  /// No description provided for @quota_meter_left.
  ///
  /// In en, this message translates to:
  /// **'{left} left today'**
  String quota_meter_left(String left);

  /// No description provided for @quota_meter_left_with_bonus.
  ///
  /// In en, this message translates to:
  /// **'{left} left today · incl. ad bonus'**
  String quota_meter_left_with_bonus(String left);

  /// No description provided for @quota_meter_watch_ad.
  ///
  /// In en, this message translates to:
  /// **'Watch ad · +{reward}'**
  String quota_meter_watch_ad(String reward);

  /// No description provided for @quota_meter_watch_ad_no_amount.
  ///
  /// In en, this message translates to:
  /// **'Watch ad · +data'**
  String get quota_meter_watch_ad_no_amount;

  /// No description provided for @quota_meter_resets.
  ///
  /// In en, this message translates to:
  /// **'Resets at midnight'**
  String get quota_meter_resets;

  /// No description provided for @connection_error_quota_unavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check today\'s free data. Check your internet connection and try again.'**
  String get connection_error_quota_unavailable;

  /// No description provided for @connection_error_ad_not_completed.
  ///
  /// In en, this message translates to:
  /// **'The ad was not completed, so no extra data was added. Please try again.'**
  String get connection_error_ad_not_completed;

  /// No description provided for @reward_error_cap_reached.
  ///
  /// In en, this message translates to:
  /// **'You already got the most extra data for today.'**
  String get reward_error_cap_reached;

  /// No description provided for @reward_error_disabled.
  ///
  /// In en, this message translates to:
  /// **'Extra data is turned off right now.'**
  String get reward_error_disabled;

  /// No description provided for @reward_error_failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add extra data. Check your connection and try again.'**
  String get reward_error_failed;

  /// No description provided for @cdn_mode_sheet_title.
  ///
  /// In en, this message translates to:
  /// **'Connection Scan Mode'**
  String get cdn_mode_sheet_title;

  /// No description provided for @aggressive_mode_badge.
  ///
  /// In en, this message translates to:
  /// **'Aggressive'**
  String get aggressive_mode_badge;

  /// No description provided for @cdn_mode_sheet_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose how hard this location is scanned for a clean IP'**
  String get cdn_mode_sheet_subtitle;

  /// No description provided for @cdn_mode_normal_label.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get cdn_mode_normal_label;

  /// No description provided for @cdn_mode_normal_desc.
  ///
  /// In en, this message translates to:
  /// **'Fast scan, good for routine connects'**
  String get cdn_mode_normal_desc;

  /// No description provided for @cdn_mode_aggressive_label.
  ///
  /// In en, this message translates to:
  /// **'Aggressive'**
  String get cdn_mode_aggressive_label;

  /// No description provided for @cdn_mode_aggressive_desc.
  ///
  /// In en, this message translates to:
  /// **'Deep 3-stage scan that also rejects throttled IPs'**
  String get cdn_mode_aggressive_desc;

  /// No description provided for @cdn_aggressive_badge.
  ///
  /// In en, this message translates to:
  /// **'AGGRESSIVE'**
  String get cdn_aggressive_badge;

  /// No description provided for @cdn_failure_prompt_message.
  ///
  /// In en, this message translates to:
  /// **'Having trouble connecting here? Try Aggressive mode for a deeper scan.'**
  String get cdn_failure_prompt_message;

  /// No description provided for @cdn_failure_prompt_action.
  ///
  /// In en, this message translates to:
  /// **'Switch to Aggressive'**
  String get cdn_failure_prompt_action;

  /// No description provided for @logs_title.
  ///
  /// In en, this message translates to:
  /// **'Engine logs'**
  String get logs_title;

  /// No description provided for @logs_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Xray core and tunnel output for troubleshooting'**
  String get logs_subtitle;

  /// No description provided for @logs_live.
  ///
  /// In en, this message translates to:
  /// **'Pause / resume live updates'**
  String get logs_live;

  /// No description provided for @logs_copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get logs_copy;

  /// No description provided for @logs_copied.
  ///
  /// In en, this message translates to:
  /// **'Logs copied'**
  String get logs_copied;

  /// No description provided for @logs_clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get logs_clear;

  /// No description provided for @logs_search_hint.
  ///
  /// In en, this message translates to:
  /// **'Search logs'**
  String get logs_search_hint;

  /// No description provided for @logs_filter_errors.
  ///
  /// In en, this message translates to:
  /// **'Errors'**
  String get logs_filter_errors;

  /// No description provided for @logs_filter_warnings.
  ///
  /// In en, this message translates to:
  /// **'Warnings'**
  String get logs_filter_warnings;

  /// No description provided for @logs_filter_info.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get logs_filter_info;

  /// No description provided for @logs_filter_other.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get logs_filter_other;

  /// No description provided for @logs_empty.
  ///
  /// In en, this message translates to:
  /// **'No log lines yet. Connect to a node and they will appear here.'**
  String get logs_empty;

  /// No description provided for @logs_android_only.
  ///
  /// In en, this message translates to:
  /// **'Engine logs are only available on Android.'**
  String get logs_android_only;

  /// No description provided for @tap_to_choose_node.
  ///
  /// In en, this message translates to:
  /// **'Tap to choose a server'**
  String get tap_to_choose_node;

  /// No description provided for @ip_copied_title.
  ///
  /// In en, this message translates to:
  /// **'IP Copied'**
  String get ip_copied_title;

  /// No description provided for @tap_to_copy_ip.
  ///
  /// In en, this message translates to:
  /// **'Tap to copy exit IP'**
  String get tap_to_copy_ip;

  /// No description provided for @back_to_home.
  ///
  /// In en, this message translates to:
  /// **'Back to Home'**
  String get back_to_home;

  /// No description provided for @open_vpn_status.
  ///
  /// In en, this message translates to:
  /// **'Open VPN status'**
  String get open_vpn_status;

  /// No description provided for @sync_cloud_nodes.
  ///
  /// In en, this message translates to:
  /// **'Sync cloud nodes'**
  String get sync_cloud_nodes;

  /// No description provided for @search_local_nodes_hint.
  ///
  /// In en, this message translates to:
  /// **'Search nodes, country, protocol...'**
  String get search_local_nodes_hint;

  /// No description provided for @sort_default.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get sort_default;

  /// No description provided for @sort_fastest.
  ///
  /// In en, this message translates to:
  /// **'Fastest'**
  String get sort_fastest;

  /// No description provided for @clean_dead_nodes.
  ///
  /// In en, this message translates to:
  /// **'Clean Dead'**
  String get clean_dead_nodes;

  /// No description provided for @clean_dead_nodes_title.
  ///
  /// In en, this message translates to:
  /// **'Clean Dead Nodes?'**
  String get clean_dead_nodes_title;

  /// No description provided for @clean_dead_nodes_msg.
  ///
  /// In en, this message translates to:
  /// **'Remove {count} unreachable local node(s)?'**
  String clean_dead_nodes_msg(String count);

  /// No description provided for @dead_nodes_cleaned_title.
  ///
  /// In en, this message translates to:
  /// **'Dead Nodes Cleaned'**
  String get dead_nodes_cleaned_title;

  /// No description provided for @no_dead_nodes_msg.
  ///
  /// In en, this message translates to:
  /// **'No unreachable nodes to remove. Run Ping All first.'**
  String get no_dead_nodes_msg;

  /// No description provided for @undo_action.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo_action;

  /// No description provided for @node_deleted_msg.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}'**
  String node_deleted_msg(String name);

  /// No description provided for @no_matching_nodes.
  ///
  /// In en, this message translates to:
  /// **'No matching local nodes'**
  String get no_matching_nodes;

  /// No description provided for @node_edit_action.
  ///
  /// In en, this message translates to:
  /// **'Edit node'**
  String get node_edit_action;

  /// No description provided for @node_delete_action.
  ///
  /// In en, this message translates to:
  /// **'Delete node'**
  String get node_delete_action;

  /// No description provided for @node_ping_action.
  ///
  /// In en, this message translates to:
  /// **'Test latency'**
  String get node_ping_action;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fa'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fa':
      return AppLocalizationsFa();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
