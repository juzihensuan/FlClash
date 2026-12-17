class _RegionSpec {
  const _RegionSpec(
    this.code,
    this.zh,
    this.en, {
    this.noAlpha2 = false,
    this.patterns = const [],
  });

  final String code;
  final List<String> zh;
  final List<String> en;
  final bool noAlpha2;
  final List<String> patterns;
}

const List<_RegionSpec> _regions = [
  _RegionSpec(
    'cn',
    ['中国', '中國', '回国', '回國', '上海', '北京', '广州', '深圳', '杭州'],
    ['china', 'shanghai', 'beijing', 'guangzhou', 'shenzhen'],
    noAlpha2: true,
    patterns: [r'(?<![a-z])cn(?!2)(?![a-z])'],
  ),
  _RegionSpec('hk', ['香港'], ['hong kong', 'hkg']),
  _RegionSpec('mo', ['澳门', '澳門'], ['macau', 'macao']),
  _RegionSpec(
    'tw',
    ['台湾', '台灣', '臺灣', '台北', '新北', '台中', '高雄', '彰化'],
    ['taiwan', 'twn', 'taipei', 'hinet'],
  ),
  _RegionSpec(
    'jp',
    ['日本', '东京', '東京', '大阪', '埼玉', '名古屋'],
    ['japan', 'jpn', 'tokyo', 'osaka', 'saitama', 'nagoya'],
  ),
  _RegionSpec(
    'kr',
    ['韩国', '韓國', '首尔', '首爾', '春川', '釜山'],
    ['korea', 'kor', 'seoul', 'busan', 'chuncheon'],
  ),
  _RegionSpec('sg', ['新加坡', '狮城', '獅城'], ['singapore', 'sgp']),
  _RegionSpec(
    'my',
    ['马来西亚', '馬來西亞', '吉隆坡'],
    ['malaysia', 'mys', 'kuala lumpur'],
  ),
  _RegionSpec('th', ['泰国', '泰國', '曼谷'], ['thailand', 'tha', 'bangkok']),
  _RegionSpec(
    'vn',
    ['越南', '河内', '胡志明', '西贡'],
    ['vietnam', 'vnm', 'hanoi', 'ho chi minh', 'saigon'],
  ),
  _RegionSpec(
    'ph',
    ['菲律宾', '菲律賓', '马尼拉', '馬尼拉'],
    ['philippines', 'phl', 'manila'],
  ),
  _RegionSpec('id', ['印尼', '印度尼西亚', '雅加达'], ['indonesia', 'idn', 'jakarta']),
  _RegionSpec('kh', ['柬埔寨', '金边'], ['cambodia', 'khm', 'phnom penh']),
  _RegionSpec('mm', ['缅甸', '緬甸', '仰光'], ['myanmar', 'mmr', 'yangon']),
  _RegionSpec(
    'in',
    ['印度', '孟买', '新德里', '班加罗尔'],
    ['india', 'ind', 'mumbai', 'delhi', 'bangalore', 'chennai'],
  ),
  _RegionSpec('pk', ['巴基斯坦', '卡拉奇'], ['pakistan', 'pak', 'karachi']),
  _RegionSpec('bd', ['孟加拉', '达卡'], ['bangladesh', 'bgd', 'dhaka']),
  _RegionSpec(
    'ae',
    ['阿联酋', '阿聯酋', '迪拜', '杜拜'],
    ['uae', 'united arab emirates', 'dubai'],
  ),
  _RegionSpec('tr', ['土耳其', '伊斯坦布尔'], ['turkey', 'turkiye', 'tur', 'istanbul']),
  _RegionSpec('il', ['以色列', '特拉维夫'], ['israel', 'isr', 'tel aviv']),
  _RegionSpec('sa', ['沙特', '沙烏地', '利雅得'], ['saudi', 'sau', 'riyadh', 'jeddah']),
  _RegionSpec('qa', ['卡塔尔', '卡達', '多哈'], ['qatar', 'qat', 'doha']),
  _RegionSpec('kz', ['哈萨克', '阿拉木图'], ['kazakhstan', 'kaz', 'almaty']),
  _RegionSpec('ge', ['格鲁吉亚', '喬治亞', '第比利斯'], ['georgia', 'geo', 'tbilisi']),
  _RegionSpec('am', ['亚美尼亚', '亞美尼亞', '埃里温'], ['armenia', 'arm', 'yerevan']),
  _RegionSpec('cy', ['塞浦路斯', '賽普勒斯', '尼科西亚'], ['cyprus', 'cyp', 'nicosia']),
  _RegionSpec(
    'gb',
    ['英国', '英國', '伦敦', '倫敦'],
    ['uk', 'gbr', 'united kingdom', 'britain', 'england', 'london'],
  ),
  _RegionSpec(
    'de',
    ['德国', '德國', '法兰克福', '柏林', '慕尼黑'],
    ['germany', 'deu', 'ger', 'frankfurt', 'berlin', 'munich'],
  ),
  _RegionSpec(
    'fr',
    ['法国', '法國', '巴黎', '马赛'],
    ['france', 'fra', 'paris', 'marseille'],
  ),
  _RegionSpec(
    'nl',
    ['荷兰', '荷蘭', '阿姆斯特丹'],
    ['netherlands', 'nld', 'holland', 'amsterdam'],
  ),
  _RegionSpec(
    'ru',
    ['俄罗斯', '俄羅斯', '莫斯科', '圣彼得堡', '海参崴', '伯力', '新西伯利亚'],
    [
      'russia',
      'rus',
      'moscow',
      'petersburg',
      'vladivostok',
      'khabarovsk',
      'novosibirsk',
    ],
  ),
  _RegionSpec('ua', ['乌克兰', '烏克蘭', '基辅'], ['ukraine', 'ukr', 'kyiv', 'kiev']),
  _RegionSpec(
    'it',
    ['意大利', '義大利', '米兰', '罗马', '羅馬'],
    ['italy', 'ita', 'milan', 'rome'],
  ),
  _RegionSpec(
    'es',
    ['西班牙', '马德里', '馬德里', '巴塞罗那'],
    ['spain', 'esp', 'madrid', 'barcelona'],
  ),
  _RegionSpec('pt', ['葡萄牙', '里斯本'], ['portugal', 'prt', 'lisbon']),
  _RegionSpec(
    'ch',
    ['瑞士', '苏黎世', '蘇黎世', '日内瓦'],
    ['switzerland', 'che', 'zurich', 'geneva'],
  ),
  _RegionSpec('se', ['瑞典', '斯德哥尔摩'], ['sweden', 'swe', 'stockholm']),
  _RegionSpec('no', ['挪威', '奥斯陆'], ['norway', 'nor', 'oslo'], noAlpha2: true),
  _RegionSpec('dk', ['丹麦', '丹麥', '哥本哈根'], ['denmark', 'dnk', 'copenhagen']),
  _RegionSpec('fi', ['芬兰', '芬蘭', '赫尔辛基'], ['finland', 'fin', 'helsinki']),
  _RegionSpec('is', ['冰岛', '冰島', '雷克雅未克'], ['iceland', 'isl', 'reykjavik']),
  _RegionSpec('ie', ['爱尔兰', '愛爾蘭', '都柏林'], ['ireland', 'irl', 'dublin']),
  _RegionSpec('be', ['比利时', '比利時', '布鲁塞尔'], ['belgium', 'bel', 'brussels']),
  _RegionSpec('at', ['奥地利', '奧地利', '维也纳'], ['austria', 'aut', 'vienna']),
  _RegionSpec('pl', ['波兰', '波蘭', '华沙'], ['poland', 'pol', 'warsaw']),
  _RegionSpec('cz', ['捷克', '布拉格'], ['czech', 'czechia', 'cze', 'prague']),
  _RegionSpec('hu', ['匈牙利', '布达佩斯'], ['hungary', 'hun', 'budapest']),
  _RegionSpec('ro', ['罗马尼亚', '羅馬尼亞', '布加勒斯特'], ['romania', 'rou', 'bucharest']),
  _RegionSpec('bg', ['保加利亚', '索菲亚'], ['bulgaria', 'bgr', 'sofia']),
  _RegionSpec('gr', ['希腊', '希臘', '雅典'], ['greece', 'grc', 'athens']),
  _RegionSpec('rs', ['塞尔维亚', '贝尔格莱德'], ['serbia', 'srb', 'belgrade']),
  _RegionSpec('ee', ['爱沙尼亚', '愛沙尼亞', '塔林'], ['estonia', 'est', 'tallinn']),
  _RegionSpec('lv', ['拉脱维亚', '里加'], ['latvia', 'lva', 'riga']),
  _RegionSpec('lt', ['立陶宛', '维尔纽斯'], ['lithuania', 'ltu', 'vilnius']),
  _RegionSpec('md', ['摩尔多瓦', '摩爾多瓦', '基希讷乌'], ['moldova', 'mda', 'chisinau']),
  _RegionSpec('lu', ['卢森堡', '盧森堡'], ['luxembourg', 'lux']),
  _RegionSpec('mt', ['马耳他', '馬耳他'], ['malta', 'mlt']),
  _RegionSpec(
    'by',
    ['白俄罗斯', '白俄羅斯', '明斯克'],
    ['belarus', 'blr', 'minsk'],
    noAlpha2: true,
  ),
  _RegionSpec(
    'us',
    [
      '美国',
      '美國',
      '洛杉矶',
      '硅谷',
      '圣何塞',
      '西雅图',
      '纽约',
      '紐約',
      '芝加哥',
      '达拉斯',
      '迈阿密',
      '凤凰城',
    ],
    [
      'usa',
      'united states',
      'america',
      'los angeles',
      'san jose',
      'silicon valley',
      'seattle',
      'new york',
      'chicago',
      'dallas',
      'miami',
      'phoenix',
    ],
  ),
  _RegionSpec(
    'ca',
    ['加拿大', '多伦多', '多倫多', '温哥华', '溫哥華', '蒙特利尔'],
    ['canada', 'toronto', 'vancouver', 'montreal'],
  ),
  _RegionSpec('mx', ['墨西哥'], ['mexico', 'mex']),
  _RegionSpec('br', ['巴西', '圣保罗', '聖保羅'], ['brazil', 'bra', 'sao paulo']),
  _RegionSpec('ar', ['阿根廷', '布宜诺斯艾利斯'], ['argentina', 'arg', 'buenos aires']),
  _RegionSpec('cl', ['智利', '圣地亚哥'], ['chile', 'chl', 'santiago']),
  _RegionSpec(
    'co',
    ['哥伦比亚', '波哥大'],
    ['colombia', 'col', 'bogota'],
    noAlpha2: true,
  ),
  _RegionSpec('pe', ['秘鲁', '秘魯', '利马'], ['peru', 'lima']),
  _RegionSpec('pa', ['巴拿马', '巴拿馬'], ['panama', 'pan']),
  _RegionSpec(
    'au',
    ['澳大利亚', '澳洲', '悉尼', '雪梨', '墨尔本', '墨爾本'],
    ['australia', 'aus', 'sydney', 'melbourne'],
  ),
  _RegionSpec(
    'nz',
    ['新西兰', '紐西蘭', '奥克兰', '奧克蘭'],
    ['new zealand', 'nzl', 'auckland'],
  ),
  _RegionSpec('za', ['南非', '约翰内斯堡'], ['south africa', 'zaf', 'johannesburg']),
  _RegionSpec('eg', ['埃及', '开罗'], ['egypt', 'egy', 'cairo']),
  _RegionSpec('ng', ['尼日利亚', '拉各斯'], ['nigeria', 'nga', 'lagos']),
  _RegionSpec('ke', ['肯尼亚', '内罗毕'], ['kenya', 'ken', 'nairobi']),
  _RegionSpec('ma', ['摩洛哥', '卡萨布兰卡'], ['morocco', 'mar', 'casablanca']),
];

class _FlagToken {
  const _FlagToken({
    this.text,
    this.raw,
    required this.code,
    required this.latin,
    required this.sortLen,
  });

  final String? text;
  final String? raw;
  final String code;
  final bool latin;
  final int sortLen;
}

String _normalize(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

String _sep(String s) => s.replaceAll(' ', r'[\s_-]*');

final ({RegExp matcher, Map<String, String> tokenToCode}) _compiled = () {
  final tokens = <_FlagToken>[];
  for (final r in _regions) {
    for (final t in r.zh) {
      tokens.add(
        _FlagToken(text: t, code: r.code, latin: false, sortLen: t.length),
      );
    }
    for (final t in r.en) {
      tokens.add(
        _FlagToken(text: t, code: r.code, latin: true, sortLen: t.length),
      );
    }
    if (!r.noAlpha2) {
      tokens.add(
        _FlagToken(
          text: r.code,
          code: r.code,
          latin: true,
          sortLen: r.code.length,
        ),
      );
    }
    for (final p in r.patterns) {
      tokens.add(
        _FlagToken(raw: p, code: r.code, latin: true, sortLen: r.code.length),
      );
    }
  }
  tokens.sort((a, b) => b.sortLen.compareTo(a.sortLen));
  final pattern = tokens
      .map((t) {
        if (t.raw != null) return t.raw!;
        final escaped = RegExp.escape(t.text!);
        return t.latin ? '(?<![a-z])${_sep(escaped)}(?![a-z])' : escaped;
      })
      .join('|');
  final map = <String, String>{};
  for (final t in tokens) {
    map[_normalize(t.raw != null ? t.code : t.text!)] = t.code;
  }
  return (matcher: RegExp(pattern), tokenToCode: map);
}();

bool hasFlagEmoji(String name) {
  final runes = name.runes.toList();
  for (var i = 0; i < runes.length; i++) {
    final a = runes[i];
    if (a == 0x1F3F3 || a == 0x1F3F4) return true;
    if (i + 1 < runes.length) {
      final b = runes[i + 1];
      if (a >= 0x1F1E6 && a <= 0x1F1FF && b >= 0x1F1E6 && b <= 0x1F1FF) {
        return true;
      }
    }
  }
  return false;
}

String? detectCountryCode(String name) {
  final runes = name.runes.toList();
  for (var i = 0; i + 1 < runes.length; i++) {
    final a = runes[i];
    final b = runes[i + 1];
    if (a >= 0x1F1E6 && a <= 0x1F1FF && b >= 0x1F1E6 && b <= 0x1F1FF) {
      return String.fromCharCodes([a - 0x1F1E6 + 0x61, b - 0x1F1E6 + 0x61]);
    }
  }
  final hit = _compiled.matcher.firstMatch(name.toLowerCase());
  if (hit == null) return null;
  return _compiled.tokenToCode[_normalize(hit.group(0)!)];
}

String? countryCodeToFlagEmoji(String? code) {
  if (code == null || code.length != 2) return null;
  final upper = code.toUpperCase();
  final a = upper.codeUnitAt(0);
  final b = upper.codeUnitAt(1);
  if (a < 0x41 || a > 0x5A || b < 0x41 || b > 0x5A) return null;
  return String.fromCharCodes([0x1F1E6 + (a - 0x41), 0x1F1E6 + (b - 0x41)]);
}

String? detectFlagEmoji(String name) =>
    countryCodeToFlagEmoji(detectCountryCode(name));

const Map<String, String> _enCountryNames = {
  'us': 'United States',
  'gb': 'United Kingdom',
  'ae': 'United Arab Emirates',
  'kr': 'South Korea',
  'hk': 'Hong Kong',
  'tw': 'Taiwan',
  'mo': 'Macau',
  'cz': 'Czechia',
  'nl': 'Netherlands',
  'nz': 'New Zealand',
  'za': 'South Africa',
  'sa': 'Saudi Arabia',
};

final Map<String, _RegionSpec> _regionByCode = {
  for (final r in _regions) r.code: r,
};

String countryDisplayName(String rawCode, {required bool chinese}) {
  final upper = rawCode.trim().toUpperCase();
  if (upper.isEmpty) return '';
  final lower = upper.toLowerCase();
  final spec = _regionByCode[lower];
  if (spec == null) return upper;
  final name = chinese
      ? spec.zh.first
      : (_enCountryNames[lower] ??
            spec.en.first
                .split(' ')
                .map(
                  (w) =>
                      w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}',
                )
                .join(' '));
  return '$name ($upper)';
}
