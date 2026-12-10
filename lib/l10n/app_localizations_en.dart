// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get language => 'Change Language';

  @override
  String get change_language_title => 'Please Choose Your Preferred Language';

  @override
  String get confirm => 'Confirm';

  @override
  String get cancel => 'Cancel';

  @override
  String get permission => 'Permission Denied';

  @override
  String get connect => 'CONNECT';

  @override
  String get serverdelay => 'Server Delay';

  @override
  String get wait => 'Wait...';

  @override
  String get import_from_clipboard => 'Import from clipboard';

  @override
  String get import_from_qrcode => 'Import from qrcode';

  @override
  String get vpnstatus => 'VPN Status :';

  @override
  String get vpnstatus_connect => 'CONNECTED';

  @override
  String get vpnstatus_not_connect => 'NOT CONNECTED';

  @override
  String get traffic_information => 'Traffic Information :';

  @override
  String get speed => 'Speed :';

  @override
  String get traffic => 'Traffic :';

  @override
  String get actions => 'Actions :';

  @override
  String get disconnect => 'DISCONNECT';

  @override
  String get ping => 'ping';

  @override
  String get error => 'Error';

  @override
  String get succesful => 'Successful';

  @override
  String get delete_config_content =>
      'Config Will Remove Permanently, Are You Sure ?';

  @override
  String get delete => 'Delete';

  @override
  String get delete_selected_config => 'Could not delete this config';

  @override
  String get remove => 'Removed';

  @override
  String get import_sub => 'Subscription Imported';

  @override
  String get import_sub_link => 'Import From Subscription ';

  @override
  String get subscription_settings => 'Subscription Group Settings ';

  @override
  String get no_subscription_found => 'Nothing to show ';

  @override
  String get update_subscription => 'Update Subscriptions';

  @override
  String get server_issue => 'Server Issue';

  @override
  String get get_servers => 'fetch servers';

  @override
  String get founded_servers => 'Servers Found';

  @override
  String get change_theme => 'Toggle theme';

  @override
  String get next => 'Next';

  @override
  String get select_config => 'Please Select A Config First';

  @override
  String get loading_title => 'Loading...';

  @override
  String get loading_content => 'Please Wait a Moment';

  @override
  String get connecting => 'Connecting...';

  @override
  String get idle => 'Idle';

  @override
  String get failed_to_load_configs => 'Failed To Load Configs';

  @override
  String get server => 'Server: ';

  @override
  String get ip_label => 'IP: ';

  @override
  String get retry => 'Retry';

  @override
  String get nav_home => 'Home';

  @override
  String get nav_nodes => 'Nodes';

  @override
  String get nav_settings => 'Setting';

  @override
  String get session_duration => 'Session Duration';

  @override
  String get node_latency_ms => 'Node Latency (ms)';

  @override
  String get available_nodes => 'Available Nodes';

  @override
  String get resolving_vpn_location => 'Resolving VPN Location...';

  @override
  String get connected_tunnel => 'Connected Tunnel';

  @override
  String get your_location_prefix => 'Your Location';

  @override
  String get detecting_location => 'Detecting Location...';

  @override
  String get connected_ip_label => 'Connected IP';

  @override
  String get resolving_endpoint => 'Resolving endpoint...';

  @override
  String get your_ip_label => 'Your IP';

  @override
  String get resolving => 'Resolving...';

  @override
  String get unknown => 'Unknown';

  @override
  String get real_ip_label => 'Real';

  @override
  String get connected_route_label => 'Connected';

  @override
  String get target_node_label => 'Target Node';

  @override
  String get none_label => 'None';

  @override
  String get switch_node => 'Switch';

  @override
  String get vpn_state_badge => 'VPN State';

  @override
  String get establishing_tunnel => 'Establishing Tunnel...';

  @override
  String get stay_until_ad_loads =>
      'Please stay on this screen until the ad loads';

  @override
  String get local_nodes_btn => 'Local Nodes';

  @override
  String get continue_to_home => 'Continue to Home';

  @override
  String get preferences_subtitle => 'Preferences';

  @override
  String get settings_title => 'Settings';

  @override
  String get theme_appearance => 'Theme Appearance';

  @override
  String get theme_light => 'Light';

  @override
  String get theme_dark => 'Dark';

  @override
  String get theme_system => 'System';

  @override
  String get app_language => 'App Language';

  @override
  String get tunnel_endpoints_subtitle => 'Tunnel Endpoints';

  @override
  String get nodes_title => 'Nodes';

  @override
  String get ping_all => 'Ping All';

  @override
  String get cloud_nodes_tab => 'Cloud Nodes';

  @override
  String get local_nodes_tab => 'Local Nodes';

  @override
  String get clipboard_action => 'Clipboard';

  @override
  String get qr_code_action => 'QR Code';

  @override
  String get sub_url_action => 'Sub URL';

  @override
  String get no_cloud_nodes => 'No cloud nodes synced yet';

  @override
  String get no_local_nodes => 'No local nodes imported yet';

  @override
  String get no_cloud_nodes_hint =>
      'Tap the sync icon above to fetch Appwrite nodes';

  @override
  String get no_local_nodes_hint =>
      'Import from Clipboard, QR Code, or Subscription URL';

  @override
  String get clipboard_empty_title => 'Clipboard Empty';

  @override
  String get clipboard_empty_msg =>
      'Copy a V2Ray link or subscription URL first.';

  @override
  String get nodes_imported_title => 'Nodes Imported';

  @override
  String get nodes_imported_msg => 'Added V2Ray node(s) from clipboard.';

  @override
  String get invalid_format_title => 'Invalid Format';

  @override
  String get invalid_format_msg =>
      'No valid vmess://, vless://, trojan://, ss://, or hy2:// links found.';

  @override
  String get import_failed_title => 'Import Failed';

  @override
  String get add_subscription_url => 'Add Subscription URL';

  @override
  String get auto_syncs_subtitle =>
      'Auto-syncs V2Ray configs on your chosen schedule';

  @override
  String get subscription_name_label => 'Subscription Name';

  @override
  String get subscription_name_hint => 'e.g. Premium EU Nodes';

  @override
  String get subscription_url_label => 'Subscription URL';

  @override
  String get auto_update_interval => 'Auto-Update Interval';

  @override
  String get manual_interval => 'Manual';

  @override
  String get every_n_hours => 'Every';

  @override
  String get save_and_fetch_configs => 'Save & Fetch Configs';

  @override
  String get subscription_synced_title => 'Subscription Synced';

  @override
  String get no_nodes_found_title => 'No Nodes Found';

  @override
  String get no_nodes_found_msg =>
      'Could not parse any V2Ray nodes from that URL.';

  @override
  String get subscription_error_title => 'Subscription Error';

  @override
  String get qr_node_added_title => 'QR Node Added';

  @override
  String get qr_node_added_msg =>
      'Scanned & imported V2Ray node(s) into Local Nodes.';

  @override
  String get invalid_qr_title => 'Invalid QR Code';

  @override
  String get invalid_qr_msg =>
      'Scanned QR code did not contain a valid V2Ray URI or subscription.';

  @override
  String get qr_scan_error_title => 'QR Scan Error';

  @override
  String get scan_v2ray_qr_title => 'Scan V2Ray QR Code';

  @override
  String get scan_v2ray_qr_subtitle =>
      'Point camera at a vmess, vless, trojan, ss, or sub QR';

  @override
  String get direct_imports => 'Direct Imports';

  @override
  String get subscription_updated_title => 'Subscription Updated';

  @override
  String get sync_failed_title => 'Sync Failed';

  @override
  String get subscription_removed_title => 'Subscription Removed';

  @override
  String get no_nodes_in_sub =>
      'No nodes in this subscription. Tap refresh to sync.';

  @override
  String get tunnel_active_title => 'Tunnel Active';

  @override
  String get tunnel_active_msg =>
      'Disconnect current session before switching nodes.';

  @override
  String get fastest_server => 'Fastest Server';

  @override
  String get fastest_server_desc =>
      'Automatically test and connect to the lowest latency node';

  @override
  String get finding_fastest_server => 'Finding fastest server...';

  @override
  String get fastest_server_connected =>
      'Already connected to the fastest server';

  @override
  String get no_reachable_servers =>
      'No reachable cloud servers found. Please check your network.';

  @override
  String get auto_connect => 'Auto Connect';

  @override
  String get fastest_server_found_title => 'Fastest Server Found';

  @override
  String get fastest_badge => 'FASTEST';

  @override
  String get unlimited => 'Unlimited';

  @override
  String get expired => 'Expired';

  @override
  String get days_left => 'd left';

  @override
  String get hours_left => 'h left';

  @override
  String get never_expires => 'No Expiry';

  @override
  String get used_label => 'Used';

  @override
  String get per_app_proxy_title => 'Per-App Proxy';

  @override
  String get per_app_proxy_subtitle =>
      'Control which apps route through the VPN tunnel';

  @override
  String get per_app_mode_proxy => 'Per-App Proxy';

  @override
  String get per_app_mode_bypass => 'Bypass Mode';

  @override
  String get per_app_mode_proxy_desc =>
      'Only selected apps will use the VPN tunnel';

  @override
  String get per_app_mode_bypass_desc =>
      'Selected apps will not use the VPN tunnel';

  @override
  String get manage_apps => 'Select Apps';

  @override
  String get selected_apps_count => 'selected';

  @override
  String get search_apps_hint => 'Search app name or package...';

  @override
  String get show_system_apps => 'System Apps';

  @override
  String get clear_selection => 'Clear';

  @override
  String get no_apps_found => 'No matching apps found';

  @override
  String get loading_apps => 'Loading installed apps...';

  @override
  String get reconnect_to_apply =>
      'Reconnect VPN to apply per-app proxy changes';

  @override
  String get connection_mode_title => 'Connection Mode';

  @override
  String get connection_mode_subtitle =>
      'Choose between system-wide VPN tunnel or local proxy';

  @override
  String get vpn_mode_label => 'VPN Mode';

  @override
  String get proxy_mode_label => 'Proxy Mode';

  @override
  String get vpn_mode_desc =>
      'Routes device traffic through a system-wide TUN interface';

  @override
  String get proxy_mode_desc =>
      'Runs local SOCKS5 (127.0.0.1:10807) & HTTP (127.0.0.1:10809) proxy only';

  @override
  String get quota_sheet_title => 'Today\'s free data is used up';

  @override
  String quota_sheet_used(String used, String limit) {
    return 'You used $used of $limit on cloud nodes today.';
  }

  @override
  String quota_sheet_pitch(String reward) {
    return 'Stay connected: one short ad gives you $reward more right now, free.';
  }

  @override
  String get quota_sheet_pitch_no_amount =>
      'Stay connected: one short ad gives you more free data right now.';

  @override
  String get quota_sheet_no_bonus =>
      'You\'ve collected all of today\'s ad bonuses.';

  @override
  String quota_sheet_watch_ad(String reward) {
    return 'Watch ad · Get $reward free';
  }

  @override
  String get quota_sheet_watch_ad_no_amount => 'Watch ad · Get free data';

  @override
  String get quota_sheet_decline => 'No thanks, I\'ll wait until tomorrow';

  @override
  String get quota_sheet_close => 'Got it';

  @override
  String get quota_sheet_resets =>
      'Free data resets every day at midnight (Tehran time).';

  @override
  String get quota_meter_title => 'Free cloud data';

  @override
  String get quota_meter_used_up => 'Used up for today';

  @override
  String quota_meter_left(String left) {
    return '$left left today';
  }

  @override
  String quota_meter_left_with_bonus(String left) {
    return '$left left today · incl. ad bonus';
  }

  @override
  String quota_meter_watch_ad(String reward) {
    return 'Watch ad · +$reward';
  }

  @override
  String get quota_meter_watch_ad_no_amount => 'Watch ad · +data';

  @override
  String get quota_meter_resets => 'Resets at midnight';

  @override
  String get connection_error_quota_unavailable =>
      'Couldn\'t check today\'s free data. Check your internet connection and try again.';

  @override
  String get connection_error_ad_not_completed =>
      'The ad was not completed, so no extra data was added. Please try again.';

  @override
  String get reward_error_cap_reached =>
      'You already got the most extra data for today.';

  @override
  String get reward_error_disabled => 'Extra data is turned off right now.';

  @override
  String get reward_error_failed =>
      'Couldn\'t add extra data. Check your connection and try again.';

  @override
  String get cdn_mode_sheet_title => 'Connection Scan Mode';

  @override
  String get aggressive_mode_badge => 'Aggressive';

  @override
  String get cdn_mode_sheet_subtitle =>
      'Choose how hard this location is scanned for a clean IP';

  @override
  String get cdn_mode_normal_label => 'Normal';

  @override
  String get cdn_mode_normal_desc => 'Fast scan, good for routine connects';

  @override
  String get cdn_mode_aggressive_label => 'Aggressive';

  @override
  String get cdn_mode_aggressive_desc =>
      'Deep 3-stage scan that also rejects throttled IPs';

  @override
  String get cdn_aggressive_badge => 'AGGRESSIVE';

  @override
  String get cdn_failure_prompt_message =>
      'Having trouble connecting here? Try Aggressive mode for a deeper scan.';

  @override
  String get cdn_failure_prompt_action => 'Switch to Aggressive';

  @override
  String get logs_title => 'Engine logs';

  @override
  String get logs_subtitle => 'Xray core and tunnel output for troubleshooting';

  @override
  String get logs_live => 'Pause / resume live updates';

  @override
  String get logs_copy => 'Copy';

  @override
  String get logs_copied => 'Logs copied';

  @override
  String get logs_clear => 'Clear';

  @override
  String get logs_search_hint => 'Search logs';

  @override
  String get logs_filter_errors => 'Errors';

  @override
  String get logs_filter_warnings => 'Warnings';

  @override
  String get logs_filter_info => 'Info';

  @override
  String get logs_filter_other => 'Other';

  @override
  String get logs_empty =>
      'No log lines yet. Connect to a node and they will appear here.';

  @override
  String get logs_android_only => 'Engine logs are only available on Android.';

  @override
  String get tap_to_choose_node => 'Tap to choose a server';

  @override
  String get ip_copied_title => 'IP Copied';

  @override
  String get tap_to_copy_ip => 'Tap to copy exit IP';

  @override
  String get back_to_home => 'Back to Home';

  @override
  String get open_vpn_status => 'Open VPN status';

  @override
  String get sync_cloud_nodes => 'Sync cloud nodes';

  @override
  String get search_local_nodes_hint => 'Search nodes, country, protocol...';

  @override
  String get sort_default => 'Default';

  @override
  String get sort_fastest => 'Fastest';

  @override
  String get clean_dead_nodes => 'Clean Dead';

  @override
  String get clean_dead_nodes_title => 'Clean Dead Nodes?';

  @override
  String clean_dead_nodes_msg(String count) {
    return 'Remove $count unreachable local node(s)?';
  }

  @override
  String get dead_nodes_cleaned_title => 'Dead Nodes Cleaned';

  @override
  String get no_dead_nodes_msg =>
      'No unreachable nodes to remove. Run Ping All first.';

  @override
  String get undo_action => 'Undo';

  @override
  String node_deleted_msg(String name) {
    return 'Removed $name';
  }

  @override
  String get no_matching_nodes => 'No matching local nodes';

  @override
  String get node_edit_action => 'Edit node';

  @override
  String get node_delete_action => 'Delete node';

  @override
  String get node_ping_action => 'Test latency';
}
