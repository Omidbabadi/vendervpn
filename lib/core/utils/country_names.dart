/// A small, pragmatic ISO 3166-1 alpha-2 → country name lookup for the
/// countries VenderVPN's cloud nodes are commonly provisioned in. Falls
/// back to the code itself when a country isn't listed, so an unknown or
/// newly-added region still renders something readable instead of crashing.
abstract class CountryNames {
  const CountryNames._();

  static const Map<String, String> _names = {
    'US': 'United States',
    'DE': 'Germany',
    'GB': 'United Kingdom',
    'FR': 'France',
    'NL': 'Netherlands',
    'CA': 'Canada',
    'JP': 'Japan',
    'SG': 'Singapore',
    'AU': 'Australia',
    'IN': 'India',
    'BR': 'Brazil',
    'TR': 'Turkey',
    'AE': 'United Arab Emirates',
    'RU': 'Russia',
    'IR': 'Iran',
    'FI': 'Finland',
    'SE': 'Sweden',
    'NO': 'Norway',
    'CH': 'Switzerland',
    'IT': 'Italy',
    'ES': 'Spain',
    'PL': 'Poland',
    'HK': 'Hong Kong',
    'KR': 'South Korea',
    'ID': 'Indonesia',
    'MY': 'Malaysia',
    'VN': 'Vietnam',
    'TH': 'Thailand',
    'UA': 'Ukraine',
    'RO': 'Romania',
    'LT': 'Lithuania',
    'LV': 'Latvia',
    'EE': 'Estonia',
    'BE': 'Belgium',
    'AT': 'Austria',
    'IE': 'Ireland',
    'PT': 'Portugal',
    'MX': 'Mexico',
    'ZA': 'South Africa',
    'IL': 'Israel',
    'SA': 'Saudi Arabia',
    'EG': 'Egypt',
    'CZ': 'Czech Republic',
    'GR': 'Greece',
    'DK': 'Denmark',
    'BG': 'Bulgaria',
    'HU': 'Hungary',
    'RS': 'Serbia',
    'MD': 'Moldova',
    'IS': 'Iceland',
    'LU': 'Luxembourg',
    'CY': 'Cyprus',
    'MT': 'Malta',
    'PH': 'Philippines',
    'TW': 'Taiwan',
    'NZ': 'New Zealand',
    'AR': 'Argentina',
    'CL': 'Chile',
    'CO': 'Colombia',
    'PA': 'Panama',
    'KZ': 'Kazakhstan',
    'AZ': 'Azerbaijan',
    'GE': 'Georgia',
    'AM': 'Armenia',
    'PK': 'Pakistan',
    'IQ': 'Iraq',
    'OM': 'Oman',
    'QA': 'Qatar',
    'KW': 'Kuwait',
    'BH': 'Bahrain',
    'JO': 'Jordan',
  };

  /// A readable name for [code] (an upper-case ISO alpha-2 code, or the
  /// special `'OTHER'` bucket). Unknown codes are returned unchanged.
  static String nameFor(String code) {
    if (code == 'OTHER') return 'Other';
    return _names[code] ?? code;
  }
}
