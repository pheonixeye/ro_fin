import 'dart:math' as math;

import '../utils/currency.dart';
import '../utils/date_utils.dart';
import '../utils/digits.dart';
import 'ai_models.dart';

class ExtractedAmount {
  const ExtractedAmount({required this.amountMinor, required this.matchedText});

  final int amountMinor;
  final String matchedText;
}

class ExtractedAmountBounds {
  const ExtractedAmountBounds({
    this.minMinor,
    this.maxMinor,
    required this.matchedText,
  });

  final int? minMinor;
  final int? maxMinor;
  final String matchedText;
}

class ExtractedDate {
  const ExtractedDate({required this.dateKey, required this.matchedText});

  final String dateKey;
  final String matchedText;
}

class ExtractedDateRange {
  const ExtractedDateRange({required this.range, required this.matchedText});

  final AiDateRange range;
  final String matchedText;
}

class ExtractedComparisonRanges {
  const ExtractedComparisonRanges({
    required this.current,
    required this.previous,
    required this.matchedText,
  });

  final ExtractedDateRange current;
  final ExtractedDateRange? previous;
  final String matchedText;
}

abstract final class BilingualParser {
  static final RegExp _diacriticsRegExp = RegExp(
    r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]',
  );

  /// Normalizes Arabic and English text for deterministic NLU matching:
  /// - converts Arabic-Indic/Persian digits to ASCII digits
  /// - removes Arabic diacritics and tatweel
  /// - normalizes Alef, Teh Marbuta, and Alef Maksura
  /// - collapses whitespace and lowercases Latin text
  static String normalize(String input) {
    var text = normalizeDigits(input)
        .replaceAll('\u200f', '')
        .replaceAll('\u200e', '')
        .replaceAll('٫', '.')
        .replaceAll('٬', ',')
        .replaceAll(_diacriticsRegExp, '');

    text = text
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ٱ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .toLowerCase();

    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<String> tokenize(String normalized) {
    final cleaned = normalized.replaceAll(
      RegExp(r'[^\p{L}\p{N}./:-]+', unicode: true),
      ' ',
    );
    return cleaned
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList(growable: false);
  }

  static int _toMinor(double value, String currencyCode) {
    final decimals = currencyDecimals(currencyCode);
    final factor = math.pow(10, decimals).toInt();
    return (value * factor).round();
  }

  /// Extracts a monetary amount in minor units from voice or typed input.
  ///
  /// Handles:
  /// - standard numbers (`250`, `1,250.50`, `٢٥٠٫٧٥`)
  /// - suffix multipliers (`1.5k`, `2k`)
  /// - Arabic spoken forms (`ميتين`, `ميتين وخمسين`, `الف ونص`, `خمسين جنيه`)
  /// - English spoken forms (`two hundred fifty`, `one thousand two hundred`)
  static ExtractedAmount? extractAmount(
    String rawInput, {
    required String currencyCode,
  }) {
    final normalized = normalize(rawInput);

    // Avoid mistaking explicit ISO / slash dates, quarters, calendar years,
    // or month-year phrases for amounts.
    final monthAlternation = _monthNames.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    var withoutDates = normalized
        .replaceAll(RegExp(r'\b\d{4}-\d{1,2}-\d{1,2}\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b'), ' ')
        .replaceAll(
          RegExp(r'\b(?:q|quarter)\s*[1-4](?:\s*(?:19|20)\d{2})?\b'),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:^|\s)الربع\s+(?:الاول|الثاني|الثالث|الرابع)(?:\s+(?:19|20)\d{2})?(?=\s|$)',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            '(?:^|\\s)(?:${monthAlternation.map(RegExp.escape).join('|')})(?:\\s+(?:19|20)\\d{2})?(?=\\s|\$)',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:^|\s)(?:in|for|during|year|of|from|since|until|through|to)\s+(?:19|20)\d{2}(?=\s|$)',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:^|\s)(?:في|سنه|عام|خلال|من|منذ|حتى)\s+(?:19|20)\d{2}(?=\s|$)',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:^|\s)(?:last|previous|past|اخر|السابق(?:ه)?)\s+\d+\s+(?:days?|weeks?|months?|years?|ايام|يوم|اسابيع|اسبوع|شهور|شهر|سنوات|سنه)(?=\s|$)',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(r'\b\d+\s+(?:days?|weeks?|months?|years?)\s+ago\b'),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:^|\s)(?:من|منذ|قبل)\s+\d+\s+(?:ايام|يوم|اسابيع|اسبوع|شهور|شهر)(?=\s|$)',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'(?:^|\s)(?:شهر|month)\s+\d{1,2}(?=\s|$)'), ' ');

    // Bare four-digit years belong to the query period when the utterance is
    // a query ("expenses 2026") but remain a possible amount on add commands
    // ("spent 2026 on rent").
    final looksLikeQuery = RegExp(
      r'\b(?:report|summary|total|average|avg|balance|balances|compare|comparison|show|list|breakdown|expenses?|income|transactions?|earnings|revenue|sales|net|spending|statement)\b|(?:تقرير|ملخص|اجمالي|متوسط|رصيد|قارن|مقارنه|عرض|اعرض|مصاريف|مصروفات|معاملات|دخل|ايرادات|مبيعات|صافي|انفاق)',
    ).hasMatch(normalized);
    final looksLikeAdd = RegExp(
      r'\b(?:add|log|record|spent|paid|pay|received|earned|bought|buy|purchased|transfer|transferred|moved)\b|(?:اضف|ضيف|سجل|صرفت|صرف|دفعت|دفع|اشتريت|قبضت|استلمت|حولت|تحويل|نقلت|سحبت|ايداع|جالي|كسبت|بعت)',
    ).hasMatch(normalized);
    if (looksLikeQuery && !looksLikeAdd) {
      withoutDates = withoutDates.replaceAll(
        RegExp(r'(?:^|\s)(?:19|20)\d{2}(?=\s|$)'),
        ' ',
      );
    }

    // 1. Numeric with optional k / thousand / ألف multiplier + half ("ونص")
    final numericPattern = RegExp(
      r'(?:[$€£]|\b(?:egp|sar|aed|kwd|usd|eur|gbp|جنيه|ج\.م|ريال|درهم|دينار|دولار)\s*)?'
      r'(\d+(?:,\d{3})*(?:\.\d+)?)'
      r'(\s*(?:k|thousand|الف|الاف|مليون|million))?'
      r'(\s*(?:و\s*نص|و\s*نصف|ونص|ونصف|و\s*ربع|وربع|and\s+a\s+half))?',
    );

    final numericMatches = numericPattern.allMatches(withoutDates).toList();
    for (final match in numericMatches) {
      final rawNumber = (match.group(1) ?? '').replaceAll(',', '');
      final base = double.tryParse(rawNumber);
      if (base == null || base <= 0) {
        continue;
      }

      // Skip bare small numbers that look like day-of-month right next to month name
      final after = withoutDates.substring(match.end).trimLeft();
      if (_startsWithMonthName(after)) {
        continue;
      }

      final multWord = (match.group(2) ?? '').trim();
      final fracWord = (match.group(3) ?? '').trim();
      var value = base;

      if (multWord == 'k' ||
          multWord == 'thousand' ||
          multWord == 'الف' ||
          multWord == 'الاف') {
        if (fracWord.contains('نص')) {
          value = value * 1000 + 500;
        } else if (fracWord.contains('ربع')) {
          value = value * 1000 + 250;
        } else {
          value *= 1000;
        }
      } else if (multWord == 'million' || multWord == 'مليون') {
        value *= 1000000;
      } else if (fracWord.isNotEmpty) {
        if (fracWord.contains('نص') || fracWord.contains('half')) {
          value += 0.5;
        } else if (fracWord.contains('ربع')) {
          value += 0.25;
        }
      }

      final minor = _toMinor(value, currencyCode);
      if (minor > 0) {
        return ExtractedAmount(
          amountMinor: minor,
          matchedText: match.group(0) ?? rawNumber,
        );
      }
    }

    // 2. Spoken Arabic number phrases
    final arabicSpoken = _extractArabicSpokenNumber(withoutDates);
    if (arabicSpoken != null && arabicSpoken.value > 0) {
      final minor = _toMinor(arabicSpoken.value, currencyCode);
      if (minor > 0) {
        return ExtractedAmount(
          amountMinor: minor,
          matchedText: arabicSpoken.matchedText,
        );
      }
    }

    // 3. Spoken English number phrases
    final englishSpoken = _extractEnglishSpokenNumber(withoutDates);
    if (englishSpoken != null && englishSpoken.value > 0) {
      final minor = _toMinor(englishSpoken.value, currencyCode);
      if (minor > 0) {
        return ExtractedAmount(
          amountMinor: minor,
          matchedText: englishSpoken.matchedText,
        );
      }
    }

    return null;
  }

  /// Extracts optional amount-range filters such as "over 100", "under 500"
  /// or "between 50 and 200" without confusing them with a transaction amount.
  static ExtractedAmountBounds? extractAmountBounds(
    String rawInput, {
    required String currencyCode,
  }) {
    final normalized = normalize(rawInput);
    String? cleanCapture(String value) {
      final text = value.trim().replaceAll(RegExp(r'[،,.;]+$'), '');
      return text.isEmpty ? null : text;
    }

    final between = RegExp(
      r'\bbetween\s+(.{1,32}?)\s+and\s+(.{1,32}?)(?=\s+(?:on|in|for|last|this|previous|past|from|to|by|per|since|until|over|above|under|below)\b|$)',
    ).firstMatch(normalized);
    if (between != null) {
      final left = extractAmount(
        cleanCapture(between.group(1)!) ?? '',
        currencyCode: currencyCode,
      );
      final right = extractAmount(
        cleanCapture(between.group(2)!) ?? '',
        currencyCode: currencyCode,
      );
      if (left != null && right != null) {
        final min = math.min(left.amountMinor, right.amountMinor);
        final max = math.max(left.amountMinor, right.amountMinor);
        return ExtractedAmountBounds(
          minMinor: min,
          maxMinor: max,
          matchedText: between.group(0)!,
        );
      }
    }

    final over = RegExp(
      r'(?:\b(?:over|above|more than|greater than|at least)\s+|(?:اكتر من|اكثر من|فوق|اعلي من|اعلى من)\s+)(.{1,28}?)(?=\s+(?:on|in|for|last|this|previous|past|from|to|by|per|since|until|and)\b|\s|$)',
    ).firstMatch(normalized);
    final under = RegExp(
      r'(?:\b(?:under|below|less than|up to|at most)\s+|(?:اقل من|تحت|حتي|حتى)\s+)(.{1,28}?)(?=\s+(?:on|in|for|last|this|previous|past|from|to|by|per|since|until|and)\b|\s|$)',
    ).firstMatch(normalized);
    final overText = over == null ? null : cleanCapture(over.group(1)!);
    final underText = under == null ? null : cleanCapture(under.group(1)!);
    final overAmount = overText == null
        ? null
        : extractAmount(overText, currencyCode: currencyCode);
    final underAmount = underText == null
        ? null
        : extractAmount(underText, currencyCode: currencyCode);
    if (overAmount != null || underAmount != null) {
      return ExtractedAmountBounds(
        minMinor: overAmount?.amountMinor,
        maxMinor: underAmount?.amountMinor,
        matchedText: (over ?? under)?.group(0) ?? '',
      );
    }
    return null;
  }

  static bool _startsWithMonthName(String text) {
    for (final name in _monthNames.keys) {
      if (text == name || text.startsWith('$name ')) {
        return true;
      }
    }
    return false;
  }

  /// Extracts a single date (for adding/removing transactions). Defaults to today.
  static ExtractedDate? extractSingleDate(String rawInput, DateTime now) {
    final normalized = normalize(rawInput);

    // ISO date: YYYY-MM-DD
    final isoMatch = RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b')
        .firstMatch(normalized);
    if (isoMatch != null) {
      final year = int.tryParse(isoMatch.group(1)!);
      final month = int.tryParse(isoMatch.group(2)!);
      final day = int.tryParse(isoMatch.group(3)!);
      if (year != null &&
          month != null &&
          day != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return ExtractedDate(
          dateKey: dateKey(DateTime(year, month, day)),
          matchedText: isoMatch.group(0)!,
        );
      }
    }

    // Slash date: DD/MM or DD/MM/YYYY
    final slashMatch = RegExp(r'\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b')
        .firstMatch(normalized);
    if (slashMatch != null) {
      final day = int.tryParse(slashMatch.group(1)!);
      final month = int.tryParse(slashMatch.group(2)!);
      var year = slashMatch.group(3) != null
          ? int.tryParse(slashMatch.group(3)!)
          : now.year;
      if (year != null && year < 100) {
        year += 2000;
      }
      if (day != null &&
          month != null &&
          year != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return ExtractedDate(
          dateKey: dateKey(DateTime(year, month, day)),
          matchedText: slashMatch.group(0)!,
        );
      }
    }

    // Day + month name ("5 ديسمبر" or "December 5" or "5 december")
    for (final entry in _monthNames.entries) {
      final mName = entry.key;
      final mNum = entry.value;
      final dayBefore = RegExp(
        '(?:^|\\s)(\\d{1,2})\\s+${RegExp.escape(mName)}(?=\\s|\$)',
      ).firstMatch(normalized);
      if (dayBefore != null) {
        final day = int.tryParse(dayBefore.group(1)!);
        if (day != null && day >= 1 && day <= 31) {
          return ExtractedDate(
            dateKey: dateKey(DateTime(now.year, mNum, day)),
            matchedText: dayBefore.group(0)!,
          );
        }
      }
      final dayAfter = RegExp(
        '(?:^|\\s)${RegExp.escape(mName)}\\s+(\\d{1,2})(?=\\s|\$)',
      ).firstMatch(normalized);
      if (dayAfter != null) {
        final day = int.tryParse(dayAfter.group(1)!);
        if (day != null && day >= 1 && day <= 31) {
          return ExtractedDate(
            dateKey: dateKey(DateTime(now.year, mNum, day)),
            matchedText: dayAfter.group(0)!,
          );
        }
      }
    }

    // Day before yesterday
    for (final phrase in <String>[
      'day before yesterday',
      'اول امبارح',
      'اول امس',
      'قبل امس',
      'قبل امبارح',
    ]) {
      if (normalized.contains(phrase)) {
        return ExtractedDate(
          dateKey: dateKey(addDays(now, -2)),
          matchedText: phrase,
        );
      }
    }

    // Yesterday
    for (final phrase in <String>['yesterday', 'امبارح', 'البارحه', 'امس']) {
      if (_containsWordOrPhrase(normalized, phrase)) {
        return ExtractedDate(
          dateKey: dateKey(addDays(now, -1)),
          matchedText: phrase,
        );
      }
    }

    // Today
    for (final phrase in <String>['today', 'اليوم', 'النهارده', 'النهاردة']) {
      if (_containsWordOrPhrase(normalized, phrase)) {
        return ExtractedDate(dateKey: dateKey(now), matchedText: phrase);
      }
    }

    // N days ago / من N أيام
    final enDaysAgo = RegExp(r'\b(\d+)\s+days?\s+ago\b').firstMatch(normalized);
    if (enDaysAgo != null) {
      final n = int.tryParse(enDaysAgo.group(1)!);
      if (n != null && n >= 0 && n <= 3650) {
        return ExtractedDate(
          dateKey: dateKey(addDays(now, -n)),
          matchedText: enDaysAgo.group(0)!,
        );
      }
    }

    final arDaysAgo = RegExp(r'\b(?:من|منذ|قبل)\s+(\d+)\s+(?:يوم|ايام)\b')
        .firstMatch(normalized);
    if (arDaysAgo != null) {
      final n = int.tryParse(arDaysAgo.group(1)!);
      if (n != null && n >= 0 && n <= 3650) {
        return ExtractedDate(
          dateKey: dateKey(addDays(now, -n)),
          matchedText: arDaysAgo.group(0)!,
        );
      }
    }

    // Weekday (e.g., "last monday", "الاثنين اللي فات")
    for (final entry in _weekdays.entries) {
      if (_containsWordOrPhrase(normalized, entry.key)) {
        final target = _mostRecentWeekday(now, entry.value);
        return ExtractedDate(dateKey: dateKey(target), matchedText: entry.key);
      }
    }

    return null;
  }

  static String _safeFormatMonthKey(String key, String locale) {
    try {
      return formatMonthKey(key, locale);
    } catch (_) {
      return key;
    }
  }

  /// Extracts a date range for aggregations and reports.
  static ExtractedDateRange? extractDateRange(String rawInput, DateTime now) {
    final normalized = normalize(rawInput);

    final explicit = _extractExplicitRange(rawInput, now);
    if (explicit != null) {
      return explicit;
    }

    // Today
    for (final phrase in <String>['today', 'اليوم', 'النهارده', 'النهاردة']) {
      if (_containsWordOrPhrase(normalized, phrase)) {
        final key = dateKey(now);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: key,
            endDateKey: key,
            labelEn: 'Today',
            labelAr: 'اليوم',
            periodCode: 'today',
          ),
          matchedText: phrase,
        );
      }
    }

    // Yesterday
    for (final phrase in <String>['yesterday', 'امبارح', 'البارحه', 'امس']) {
      if (_containsWordOrPhrase(normalized, phrase)) {
        final key = dateKey(addDays(now, -1));
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: key,
            endDateKey: key,
            labelEn: 'Yesterday',
            labelAr: 'أمس',
            periodCode: 'yesterday',
          ),
          matchedText: phrase,
        );
      }
    }

    // Last N months ("last 3 months", "previous 4 months", "اخر 3 شهور")
    final lastMonthsEn = RegExp(r'\b(?:last|previous|past)\s+(\d+)\s+months?\b')
        .firstMatch(normalized);
    final lastMonthsAr = RegExp(
      r'(?:^|\s)(?:اخر|اخر|السابق(?:ه)?)\s+(\d+)\s+(?:شهور|شهر|اشهر)(?=\s|$)',
    ).firstMatch(normalized);
    final monthsMatch = lastMonthsEn ?? lastMonthsAr;
    if (monthsMatch != null) {
      final count = int.tryParse(monthsMatch.group(1)!)?.clamp(1, 36);
      if (count != null) {
        final start = DateTime(now.year, now.month - (count - 1), 1);
        final end = endOfMonth(now);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(start),
            endDateKey: dateKey(end),
            labelEn: 'Last $count months',
            labelAr: 'آخر $count أشهر',
          ),
          matchedText: monthsMatch.group(0)!,
        );
      }
    }

    // Last N weeks ("last 2 weeks", "اخر 3 أسابيع")
    final lastWeeksEn = RegExp(r'\b(?:last|previous|past)\s+(\d+)\s+weeks?\b')
        .firstMatch(normalized);
    final lastWeeksAr = RegExp(
      r'(?:^|\s)(?:اخر|السابق(?:ه)?)\s+(\d+)\s+(?:اسابيع|اسبوع)(?=\s|$)',
    ).firstMatch(normalized);
    final weeksMatch = lastWeeksEn ?? lastWeeksAr;
    if (weeksMatch != null) {
      final count = int.tryParse(weeksMatch.group(1)!)?.clamp(1, 104);
      if (count != null) {
        final start = addDays(now, -(count * 7 - 1));
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(start),
            endDateKey: dateKey(now),
            labelEn: 'Last $count weeks',
            labelAr: 'آخر $count أسابيع',
          ),
          matchedText: weeksMatch.group(0)!,
        );
      }
    }

    // Last N years ("last 2 years", "اخر 3 سنوات")
    final lastYearsEn = RegExp(r'\b(?:last|previous|past)\s+(\d+)\s+years?\b')
        .firstMatch(normalized);
    final lastYearsAr = RegExp(
      r'(?:^|\s)(?:اخر|السابق(?:ه)?)\s+(\d+)\s+(?:سنوات|سنه|اعوام|عام)(?=\s|$)',
    ).firstMatch(normalized);
    final yearsMatch = lastYearsEn ?? lastYearsAr;
    if (yearsMatch != null) {
      final count = int.tryParse(yearsMatch.group(1)!)?.clamp(1, 20);
      if (count != null) {
        final startYear = now.year - (count - 1);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: '$startYear-01-01',
            endDateKey: '${now.year}-12-31',
            labelEn: 'Last $count years',
            labelAr: 'آخر $count سنوات',
          ),
          matchedText: yearsMatch.group(0)!,
        );
      }
    }

    // Last N days ("last 7 days", "previous 30 days", "اخر 7 ايام")
    final lastDaysEn = RegExp(r'\b(?:last|previous|past)\s+(\d+)\s+days?\b')
        .firstMatch(normalized);
    final lastDaysAr = RegExp(
      r'(?:^|\s)(?:اخر|السابق(?:ه)?)\s+(\d+)\s+(?:ايام|يوم)(?=\s|$)',
    ).firstMatch(normalized);
    final daysMatch = lastDaysEn ?? lastDaysAr;
    if (daysMatch != null) {
      final count = int.tryParse(daysMatch.group(1)!)?.clamp(1, 365);
      if (count != null) {
        final start = addDays(now, -(count - 1));
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(start),
            endDateKey: dateKey(now),
            labelEn: 'Last $count days',
            labelAr: 'آخر $count أيام',
            periodCode: count == 7
                ? 'last_7_days'
                : count == 30
                ? 'last_30_days'
                : null,
          ),
          matchedText: daysMatch.group(0)!,
        );
      }
    }

    // Quarters (this/last quarter, Q1 2026, الربع الأول 2026)
    final quarter = _extractQuarterRange(normalized, now);
    if (quarter != null) {
      return quarter;
    }

    // A standalone calendar year ("report 2026", "expenses 2025").
    final withoutExplicitDates = normalized
        .replaceAll(RegExp(r'\b\d{4}-\d{1,2}-\d{1,2}\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b'), ' ');
    final yearMatch = RegExp(r'(?:^|\s)((?:19|20)\d{2})(?=\s|$)')
        .firstMatch(withoutExplicitDates);
    if (yearMatch != null) {
      final year = int.parse(yearMatch.group(1)!);
      return ExtractedDateRange(
        range: AiDateRange(
          startDateKey: '$year-01-01',
          endDateKey: '$year-12-31',
          labelEn: 'Year $year',
          labelAr: 'سنة $year',
        ),
        matchedText: yearMatch.group(1)!,
      );
    }

    // Last week
    for (final phrase in <String>[
      'last week',
      'previous week',
      'past week',
      'the past week',
      'the last week',
      'week ago',
      'الاسبوع الماضي',
      'الاسبوع اللي فات',
      'الاسبوع الفائت',
      'الاسبوع السابق',
      'الاسبوع الاخير',
      'اخر اسبوع',
      'الاسبوع المنصرم',
    ]) {
      if (normalized.contains(phrase)) {
        final startOfThisWeek = _startOfWeek(now);
        final start = addDays(startOfThisWeek, -7);
        final end = addDays(startOfThisWeek, -1);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(start),
            endDateKey: dateKey(end),
            labelEn: 'Last week',
            labelAr: 'الأسبوع الماضي',
            periodCode: 'last_week',
          ),
          matchedText: phrase,
        );
      }
    }

    // This week (including "weekly report" aliases)
    for (final phrase in <String>[
      'this week',
      'current week',
      'weekly',
      'this weekly',
      'هذا الاسبوع',
      'الاسبوع ده',
      'الاسبوع الحالي',
      'الاسبوع دا',
      'هالاسبوع',
      'اسبوعي',
      'اسبوعيه',
    ]) {
      if (normalized.contains(phrase)) {
        final start = _startOfWeek(now);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(start),
            endDateKey: dateKey(now),
            labelEn: 'This week',
            labelAr: 'هذا الأسبوع',
            periodCode: 'this_week',
          ),
          matchedText: phrase,
        );
      }
    }

    // Last month
    for (final phrase in <String>[
      'last month',
      'previous month',
      'past month',
      'the last month',
      'the past month',
      'الشهر الماضي',
      'الشهر السابق',
      'الشهر اللي فات',
      'الشهر الفائت',
      'الشهر الاخير',
      'اخر شهر',
      'الشهر المنصرم',
    ]) {
      if (normalized.contains(phrase)) {
        final target = DateTime(now.year, now.month - 1);
        final key = monthKey(target);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(startOfMonth(target)),
            endDateKey: dateKey(endOfMonth(target)),
            labelEn: _safeFormatMonthKey(key, 'en'),
            labelAr: _safeFormatMonthKey(key, 'ar'),
            monthKey: key,
            periodCode: 'last_month',
          ),
          matchedText: phrase,
        );
      }
    }

    // This month (including "monthly report" aliases)
    for (final phrase in <String>[
      'this month',
      'current month',
      'monthly',
      'هذا الشهر',
      'الشهر ده',
      'الشهر الحالي',
      'الشهر دا',
      'هالشهر',
      'شهري',
      'شهريه',
    ]) {
      if (normalized.contains(phrase)) {
        final key = monthKey(now);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(startOfMonth(now)),
            endDateKey: dateKey(endOfMonth(now)),
            labelEn: _safeFormatMonthKey(key, 'en'),
            labelAr: _safeFormatMonthKey(key, 'ar'),
            monthKey: key,
            periodCode: 'this_month',
          ),
          matchedText: phrase,
        );
      }
    }

    // Last year
    for (final phrase in <String>[
      'last year',
      'previous year',
      'past year',
      'السنه الماضيه',
      'السنه السابقه',
      'السنه اللي فاتت',
      'السنه الاخيره',
      'اخر سنه',
      'العام الماضي',
      'العام السابق',
      'العام اللي فات',
    ]) {
      if (normalized.contains(phrase)) {
        final year = now.year - 1;
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: '$year-01-01',
            endDateKey: '$year-12-31',
            labelEn: '$year',
            labelAr: '$year',
            periodCode: 'last_year',
          ),
          matchedText: phrase,
        );
      }
    }

    // This year (including "annual"/"yearly report" aliases)
    for (final phrase in <String>[
      'this year',
      'current year',
      'annual',
      'yearly',
      'هذه السنه',
      'السنه دي',
      'العام الحالي',
      'السنه الحاليه',
      'سنوي',
      'سنويه',
    ]) {
      if (normalized.contains(phrase)) {
        final year = now.year;
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: '$year-01-01',
            endDateKey: '$year-12-31',
            labelEn: '$year',
            labelAr: '$year',
            periodCode: 'this_year',
          ),
          matchedText: phrase,
        );
      }
    }

    // All time
    for (final phrase in <String>[
      'all time',
      'ever',
      'always',
      'كل الوقت',
      'طول الوقت',
      'من البدايه',
      'كل المعاملات',
    ]) {
      if (normalized.contains(phrase)) {
        return ExtractedDateRange(
          range: const AiDateRange(
            labelEn: 'All time',
            labelAr: 'كل الوقت',
            periodCode: 'all_time',
          ),
          matchedText: phrase,
        );
      }
    }

    // "month 11" / "شهر 11"
    final monthNumMatch = RegExp(r'(?:^|\s)(?:month|شهر)\s+(\d{1,2})(?=\s|$)')
        .firstMatch(normalized);
    if (monthNumMatch != null) {
      final m = int.tryParse(monthNumMatch.group(1)!);
      if (m != null && m >= 1 && m <= 12) {
        final year = m > now.month ? now.year - 1 : now.year;
        final target = DateTime(year, m);
        final key = monthKey(target);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(startOfMonth(target)),
            endDateKey: dateKey(endOfMonth(target)),
            labelEn: _safeFormatMonthKey(key, 'en'),
            labelAr: _safeFormatMonthKey(key, 'ar'),
            monthKey: key,
          ),
          matchedText: monthNumMatch.group(0)!,
        );
      }
    }

    // Named month ("November", "نوفمبر") with optional year
    for (final entry in _monthNames.entries) {
      final regex = RegExp(
        '(?:^|\\s)${RegExp.escape(entry.key)}(?:\\s+(\\d{4}))?(?=\\s|\$)',
      );
      final match = regex.firstMatch(normalized);
      if (match != null) {
        final explicitYear = match.group(1) != null
            ? int.tryParse(match.group(1)!)
            : null;
        final year =
            explicitYear ?? (entry.value > now.month ? now.year - 1 : now.year);
        final target = DateTime(year, entry.value);
        final key = monthKey(target);
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: dateKey(startOfMonth(target)),
            endDateKey: dateKey(endOfMonth(target)),
            labelEn: _safeFormatMonthKey(key, 'en'),
            labelAr: _safeFormatMonthKey(key, 'ar'),
            monthKey: key,
          ),
          matchedText: match.group(0)!,
        );
      }
    }

    return null;
  }

  static DateTime? _validDate(int? year, int? month, int? day) {
    if (year == null || month == null || day == null) {
      return null;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  static ExtractedDateRange? _extractExplicitRange(
    String rawInput,
    DateTime now,
  ) {
    final normalized = normalize(rawInput);

    // Two explicit calendar dates: YYYY-MM-DD or DD/MM/YYYY.
    final parsed = <({int offset, DateTime date, String text})>[];
    for (final match in RegExp(
      r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b',
    ).allMatches(normalized)) {
      final date = _validDate(
        int.tryParse(match.group(1)!),
        int.tryParse(match.group(2)!),
        int.tryParse(match.group(3)!),
      );
      if (date != null) {
        parsed.add((offset: match.start, date: date, text: match.group(0)!));
      }
    }
    for (final match in RegExp(
      r'\b(\d{1,2})/(\d{1,2})/(\d{2,4})\b',
    ).allMatches(normalized)) {
      var year = int.tryParse(match.group(3)!);
      if (year != null && year < 100) {
        year += 2000;
      }
      final date = _validDate(
        year,
        int.tryParse(match.group(2)!),
        int.tryParse(match.group(1)!),
      );
      if (date != null) {
        parsed.add((offset: match.start, date: date, text: match.group(0)!));
      }
    }
    parsed.sort((a, b) => a.offset.compareTo(b.offset));
    if (parsed.length >= 2) {
      var start = parsed.first.date;
      var end = parsed[1].date;
      if (start.isAfter(end)) {
        final swap = start;
        start = end;
        end = swap;
      }
      final startKey = dateKey(start);
      final endKey = dateKey(end);
      return ExtractedDateRange(
        range: AiDateRange(
          startDateKey: startKey,
          endDateKey: endKey,
          labelEn: '$startKey → $endKey',
          labelAr: '$startKey ← $endKey',
        ),
        matchedText: '${parsed.first.text} - ${parsed[1].text}',
      );
    }

    if (parsed.length == 1) {
      final key = dateKey(parsed.single.date);
      if (RegExp(r'(?:^|\s)(?:since|from|منذ|من)\s+').hasMatch(normalized)) {
        return ExtractedDateRange(
          range: AiDateRange(
            startDateKey: key,
            endDateKey: dateKey(now),
            labelEn: 'Since $key',
            labelAr: 'منذ $key',
          ),
          matchedText: parsed.single.text,
        );
      }
      if (RegExp(r'(?:^|\s)(?:until|till|to|حتى|لغايه)\s+')
          .hasMatch(normalized)) {
        return ExtractedDateRange(
          range: AiDateRange(
            endDateKey: key,
            labelEn: 'Until $key',
            labelAr: 'حتى $key',
          ),
          matchedText: parsed.single.text,
        );
      }
      return ExtractedDateRange(
        range: AiDateRange(
          startDateKey: key,
          endDateKey: key,
          labelEn: key,
          labelAr: key,
        ),
        matchedText: parsed.single.text,
      );
    }

    // Two named months: "from January 2026 to March 2026", "من يناير إلى مارس".
    final monthKeys = _monthNames.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final monthPattern = RegExp(
      '(?:^|\\s)(${monthKeys.map(RegExp.escape).join('|')})'
      '(?:\\s+(\\d{4}))?(?=\\s|\$)',
    );
    final monthMatches = monthPattern.allMatches(normalized).toList();
    final monthHits = <({int month, int year, int offset})>[];
    for (final match in monthMatches) {
      final month = _monthNames[match.group(1)];
      if (month == null) continue;
      final explicitYear = int.tryParse(match.group(2) ?? '');
      final year =
          explicitYear ?? (month > now.month ? now.year - 1 : now.year);
      monthHits.add((month: month, year: year, offset: match.start));
    }
    monthHits.sort((a, b) => a.offset.compareTo(b.offset));
    final unique = <({int month, int year, int offset})>[];
    for (final hit in monthHits) {
      if (unique.isEmpty || unique.last.offset != hit.offset) {
        unique.add(hit);
      }
    }
    if (unique.length >= 2) {
      var first = DateTime(unique.first.year, unique.first.month, 1);
      var last = DateTime(unique[1].year, unique[1].month, 1);
      if (first.isAfter(last)) {
        final swap = first;
        first = last;
        last = swap;
      }
      final firstKey = monthKey(first);
      final lastKey = monthKey(last);
      return ExtractedDateRange(
        range: AiDateRange(
          startDateKey: dateKey(startOfMonth(first)),
          endDateKey: dateKey(endOfMonth(last)),
          labelEn:
              '${_safeFormatMonthKey(firstKey, 'en')} → ${_safeFormatMonthKey(lastKey, 'en')}',
          labelAr:
              '${_safeFormatMonthKey(firstKey, 'ar')} ← ${_safeFormatMonthKey(lastKey, 'ar')}',
        ),
        matchedText:
            '${unique.first.month}/${unique.first.year} - ${unique[1].month}/${unique[1].year}',
      );
    }

    return null;
  }

  static ExtractedDateRange? _extractQuarterRange(
    String normalized,
    DateTime now,
  ) {
    DateTime quarterStart(int year, int quarter) {
      return DateTime(year, (quarter - 1) * 3 + 1, 1);
    }

    AiDateRange makeRange(
      int year,
      int quarter,
      String matched, {
      String? periodCode,
    }) {
      final start = quarterStart(year, quarter);
      final end = DateTime(year, quarter * 3 + 1, 0);
      return AiDateRange(
        startDateKey: dateKey(start),
        endDateKey: dateKey(end),
        labelEn: 'Q$quarter $year',
        labelAr: 'الربع $quarter $year',
        periodCode: periodCode ?? '$year-Q$quarter',
      );
    }

    for (final phrase in <String>[
      'this quarter',
      'current quarter',
      'quarterly',
      'هذا الربع',
      'الربع الحالي',
      'الربع ده',
      'ربع سنوي',
    ]) {
      if (_containsWordOrPhrase(normalized, phrase)) {
        final q = ((now.month - 1) ~/ 3) + 1;
        return ExtractedDateRange(
          range: makeRange(now.year, q, phrase, periodCode: 'this_quarter'),
          matchedText: phrase,
        );
      }
    }
    for (final phrase in <String>[
      'last quarter',
      'previous quarter',
      'الربع الماضي',
      'الربع السابق',
      'الربع اللي فات',
    ]) {
      if (_containsWordOrPhrase(normalized, phrase)) {
        final currentQuarter = ((now.month - 1) ~/ 3) + 1;
        final prevQuarter = currentQuarter == 1 ? 4 : currentQuarter - 1;
        final prevYear = currentQuarter == 1 ? now.year - 1 : now.year;
        return ExtractedDateRange(
          range: makeRange(
            prevYear,
            prevQuarter,
            phrase,
            periodCode: 'last_quarter',
          ),
          matchedText: phrase,
        );
      }
    }
    final enQ = RegExp(r'\b(?:q|quarter)\s*([1-4])(?:\s*(20\d{2}))?\b')
        .firstMatch(normalized);
    if (enQ != null) {
      final q = int.tryParse(enQ.group(1)!);
      if (q != null && q >= 1 && q <= 4) {
        final year = int.tryParse(enQ.group(2) ?? '') ?? now.year;
        return ExtractedDateRange(
          range: makeRange(year, q, enQ.group(0)!),
          matchedText: enQ.group(0)!,
        );
      }
    }
    final arQ = RegExp(
      r'(?:^|\s)الربع\s+(الاول|الثاني|الثالث|الرابع)(?:\s+(20\d{2}))?(?=\s|$)',
    ).firstMatch(normalized);
    if (arQ != null) {
      final ordinals = <String, int>{
        'الاول': 1,
        'الثاني': 2,
        'الثالث': 3,
        'الرابع': 4,
      };
      final q = ordinals[arQ.group(1)!];
      if (q != null) {
        final year = int.tryParse(arQ.group(2) ?? '') ?? now.year;
        return ExtractedDateRange(
          range: makeRange(year, q, arQ.group(0)!),
          matchedText: arQ.group(0)!,
        );
      }
    }
    return null;
  }

  /// Splits comparison queries into two explicit periods where possible.
  ///
  /// Supports "compare X vs Y", "X compared to Y", and Arabic "قارن X مقابل Y".
  static ExtractedComparisonRanges? extractComparisonRanges(
    String rawInput,
    DateTime now,
  ) {
    final normalized = normalize(rawInput);
    final candidates = <(String, String)>[];

    final compareSplit = RegExp(
      r'compare\s+(?:between\s+)?(.+?)\s+(?:to|with|and)\s+(.+)',
    ).firstMatch(normalized);
    if (compareSplit != null) {
      candidates.add((compareSplit.group(1)!, compareSplit.group(2)!));
    }
    final arCompare = RegExp(
      r'قارن\s+(?:بين\s+)?(.+?)\s+(?:مقابل|ضد|مع)\s+(.+)',
    ).firstMatch(normalized);
    if (arCompare != null) {
      candidates.add((arCompare.group(1)!, arCompare.group(2)!));
    }
    final arCompareWaw = RegExp(r'قارن\s+(?:بين\s+)?(.+?)\s+و(.+)')
        .firstMatch(normalized);
    if (arCompareWaw != null) {
      candidates.add((arCompareWaw.group(1)!, arCompareWaw.group(2)!));
    }
    final arCompareBi = RegExp(r'قارن\s+(?:بين\s+)?(.+?)\s+ب(.+)')
        .firstMatch(normalized);
    if (arCompareBi != null) {
      candidates.add((arCompareBi.group(1)!, arCompareBi.group(2)!));
    }
    final differenceBetween = RegExp(
      r'(?:difference|comparison)\s+(?:between\s+)?(.+?)\s+(?:and|to|with)\s+(.+)',
    ).firstMatch(normalized);
    if (differenceBetween != null) {
      candidates.add((
        differenceBetween.group(1)!,
        differenceBetween.group(2)!,
      ));
    }
    final arDifference = RegExp(r'(?:الفرق|مقارنه)\s+(?:بين\s+)?(.+?)\s+و(.+)')
        .firstMatch(normalized);
    if (arDifference != null) {
      candidates.add((arDifference.group(1)!, arDifference.group(2)!));
    }
    final delimiter = RegExp(
      r'\s+(?:vs\.?|versus|compared\s+(?:to|with)|against|مقابل|ضد)\s+',
    ).firstMatch(normalized);
    if (delimiter != null) {
      candidates.add((
        normalized.substring(0, delimiter.start),
        normalized.substring(delimiter.end),
      ));
    }

    for (final (left, right) in candidates) {
      final leftRange = extractDateRange(left, now);
      final rightRange = extractDateRange(right, now);
      if (leftRange != null && rightRange != null) {
        var previous = rightRange;
        final rightNorm = normalize(right);
        final sameRange =
            leftRange.range.startDateKey == rightRange.range.startDateKey &&
            leftRange.range.endDateKey == rightRange.range.endDateKey;
        final previousWord = RegExp(
          r'\b(?:previous|prior|preceding|last|past)\b|السابق|الماضي|قبل',
        ).hasMatch(rightNorm);
        if (sameRange && previousWord) {
          final shifted = previousRange(leftRange.range);
          if (shifted != null) {
            previous = ExtractedDateRange(
              range: shifted,
              matchedText: rightRange.matchedText,
            );
          }
        }
        return ExtractedComparisonRanges(
          current: leftRange,
          previous: previous,
          matchedText: '${leftRange.matchedText} / ${previous.matchedText}',
        );
      }
      if (leftRange != null) {
        return ExtractedComparisonRanges(
          current: leftRange,
          previous: null,
          matchedText: leftRange.matchedText,
        );
      }
    }
    return null;
  }

  /// Returns the period immediately before [range] with equal length.
  ///
  /// Month-labelled ranges use the previous calendar month; explicit ranges
  /// shift by the same number of days.
  static AiDateRange? previousRange(AiDateRange range) {
    if (range.monthKey != null) {
      final prevMonth = shiftMonthKey(range.monthKey!, -1);
      return AiDateRange(
        startDateKey: '$prevMonth-01',
        endDateKey: dateKey(endOfMonth(parseMonthKey(prevMonth))),
        labelEn: formatMonthKey(prevMonth, 'en'),
        labelAr: formatMonthKey(prevMonth, 'ar'),
        monthKey: prevMonth,
      );
    }
    final startKey = range.startDateKey;
    final endKey = range.endDateKey;
    // Open-ended ranges ("since ..." / "until ...") do not have a meaningful
    // equal-length previous period.
    if (startKey == null || endKey == null) {
      return null;
    }
    final start = parseDateKey(startKey);
    final end = parseDateKey(endKey);
    final spanDays = end.difference(start).inDays + 1;
    if (spanDays <= 0) {
      return null;
    }
    final prevEnd = addDays(start, -1);
    final prevStart = addDays(prevEnd, -(spanDays - 1));
    final prevStartKey = dateKey(prevStart);
    final prevEndKey = dateKey(prevEnd);
    return AiDateRange(
      startDateKey: prevStartKey,
      endDateKey: prevEndKey,
      labelEn: '$prevStartKey → $prevEndKey',
      labelAr: '$prevStartKey ← $prevEndKey',
    );
  }

  static const List<String> canonicalPeriodCodes = <String>[
    'today',
    'yesterday',
    'this_week',
    'last_week',
    'this_month',
    'last_month',
    'this_quarter',
    'last_quarter',
    'this_year',
    'last_year',
    'last_7_days',
    'last_30_days',
    'all_time',
    'custom',
  ];

  /// Resolves a canonical period code emitted by the local LLM into the same
  /// deterministic date range the built-in parser would produce.
  static ExtractedDateRange? extractCanonicalPeriod(String code, DateTime now) {
    final normalized = code
        .trim()
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    final phrase = switch (normalized) {
      'today' => 'today',
      'yesterday' => 'yesterday',
      'this_week' || 'weekly' => 'this week',
      'last_week' || 'previous_week' || 'past_week' => 'last week',
      'this_month' || 'monthly' => 'this month',
      'last_month' || 'previous_month' || 'past_month' => 'last month',
      'this_quarter' || 'quarterly' => 'this quarter',
      'last_quarter' || 'previous_quarter' => 'last quarter',
      'this_year' || 'yearly' || 'annual' => 'this year',
      'last_year' || 'previous_year' => 'last year',
      'last_7_days' || 'last_7_day' => 'last 7 days',
      'last_30_days' || 'last_30_day' => 'last 30 days',
      'all_time' || 'ever' => 'all time',
      _ => null,
    };
    if (phrase == null) {
      return null;
    }
    return extractDateRange(phrase, now);
  }

  static AiDateRange defaultMonthRange(DateTime now) {
    final key = monthKey(now);
    return AiDateRange(
      startDateKey: dateKey(startOfMonth(now)),
      endDateKey: dateKey(endOfMonth(now)),
      labelEn: _safeFormatMonthKey(key, 'en'),
      labelAr: _safeFormatMonthKey(key, 'ar'),
      monthKey: key,
      periodCode: 'this_month',
      source: AiPeriodSource.defaultFallback,
    );
  }

  static DateTime _startOfWeek(DateTime date) {
    // Saturday as start of week in Egypt/Gulf financial workflows if Saturday..Friday,
    // or Monday for standard ISO — using Monday (weekday == 1) is predictable across locales.
    final diff = date.weekday - DateTime.monday;
    return DateTime(date.year, date.month, date.day - diff);
  }

  static DateTime _mostRecentWeekday(DateTime now, int targetWeekday) {
    var diff = now.weekday - targetWeekday;
    if (diff <= 0) {
      diff += 7;
    }
    return addDays(now, -diff);
  }

  static bool _containsWordOrPhrase(String normalized, String phrase) {
    final pattern = RegExp('(?:^|\\s)${RegExp.escape(phrase)}(?:\\s|\$)');
    return pattern.hasMatch(normalized);
  }

  static ({double value, String matchedText})? _extractArabicSpokenNumber(
    String normalized,
  ) {
    final tokens = tokenize(normalized);
    var total = 0.0;
    var current = 0.0;
    var matched = <String>[];
    var active = false;

    for (var i = 0; i < tokens.length; i++) {
      final raw = tokens[i];
      final stripped = raw.startsWith('و') && raw.length > 2
          ? raw.substring(1)
          : raw;
      final token =
          (_arabicNumeralValues.containsKey(stripped) ||
              stripped == 'نص' ||
              stripped == 'نصف' ||
              stripped == 'ربع')
          ? stripped
          : raw;

      if (token == 'و' && active) {
        matched.add(raw);
        continue;
      }

      if ((token == 'نص' || token == 'نصف') && active) {
        if (current >= 1000 || total >= 1000) {
          total += 500;
        } else {
          current += 0.5;
        }
        matched.add(raw);
        continue;
      }

      if (token == 'ربع' && active) {
        if (current >= 1000 || total >= 1000) {
          total += 250;
        } else {
          current += 0.25;
        }
        matched.add(raw);
        continue;
      }

      final val = _arabicNumeralValues[token];
      if (val != null) {
        active = true;
        matched.add(raw);
        if (val == 1000) {
          total += (current == 0 ? 1 : current) * 1000;
          current = 0;
        } else if (val == 2000) {
          total += 2000;
          current = 0;
        } else if (val == 1000000) {
          total += (current == 0 ? 1 : current) * 1000000;
          current = 0;
        } else {
          current += val;
        }
      } else if (active) {
        break;
      }
    }

    final result = total + current;
    if (!active || result <= 0) {
      return null;
    }
    return (value: result, matchedText: matched.join(' '));
  }

  static ({double value, String matchedText})? _extractEnglishSpokenNumber(
    String normalized,
  ) {
    final tokens = tokenize(normalized);
    var total = 0.0;
    var current = 0.0;
    var active = false;
    final matched = <String>[];

    for (final token in tokens) {
      if (token == 'and' && active) {
        matched.add(token);
        continue;
      }
      final val = _englishNumeralValues[token];
      if (val != null) {
        active = true;
        matched.add(token);
        if (val == 100) {
          current = (current == 0 ? 1 : current) * 100;
        } else if (val == 1000 || val == 1000000) {
          total += (current == 0 ? 1 : current) * val;
          current = 0;
        } else {
          current += val;
        }
      } else if (active) {
        break;
      }
    }

    final result = total + current;
    if (!active || result <= 0) {
      return null;
    }
    return (value: result, matchedText: matched.join(' '));
  }

  static const Map<String, int> _monthNames = <String, int>{
    'january': 1,
    'jan': 1,
    'يناير': 1,
    'كانون الثاني': 1,
    'february': 2,
    'feb': 2,
    'فبراير': 2,
    'شباط': 2,
    'march': 3,
    'mar': 3,
    'مارس': 3,
    'اذار': 3,
    'april': 4,
    'apr': 4,
    'ابريل': 4,
    'نيسان': 4,
    'may': 5,
    'مايو': 5,
    'ايار': 5,
    'june': 6,
    'jun': 6,
    'يونيو': 6,
    'حزيران': 6,
    'july': 7,
    'jul': 7,
    'يوليو': 7,
    'تموز': 7,
    'august': 8,
    'aug': 8,
    'اغسطس': 8,
    'اب': 8,
    'september': 9,
    'sep': 9,
    'sept': 9,
    'سبتمبر': 9,
    'ايلول': 9,
    'october': 10,
    'oct': 10,
    'اكتوبر': 10,
    'تشرين الاول': 10,
    'november': 11,
    'nov': 11,
    'نوفمبر': 11,
    'تشرين الثاني': 11,
    'december': 12,
    'dec': 12,
    'ديسمبر': 12,
    'كانون الاول': 12,
  };

  static const Map<String, int> _weekdays = <String, int>{
    'monday': DateTime.monday,
    'الاثنين': DateTime.monday,
    'الاتنين': DateTime.monday,
    'tuesday': DateTime.tuesday,
    'الثلاثاء': DateTime.tuesday,
    'التلات': DateTime.tuesday,
    'wednesday': DateTime.wednesday,
    'الاربعاء': DateTime.wednesday,
    'الاربع': DateTime.wednesday,
    'thursday': DateTime.thursday,
    'الخميس': DateTime.thursday,
    'friday': DateTime.friday,
    'الجمعه': DateTime.friday,
    'saturday': DateTime.saturday,
    'السبت': DateTime.saturday,
    'sunday': DateTime.sunday,
    'الاحد': DateTime.sunday,
    'الحد': DateTime.sunday,
  };

  static const Map<String, double> _arabicNumeralValues = <String, double>{
    'واحد': 1,
    'اتنين': 2,
    'اثنين': 2,
    'تلاته': 3,
    'ثلاثه': 3,
    'تلات': 3,
    'ثلاث': 3,
    'اربعه': 4,
    'اربع': 4,
    'خمسه': 5,
    'خمس': 5,
    'سته': 6,
    'ست': 6,
    'سبعه': 7,
    'سبع': 7,
    'تمانيه': 8,
    'ثمانيه': 8,
    'تسعه': 9,
    'تسع': 9,
    'عشره': 10,
    'عشر': 10,
    'حداشر': 11,
    'احد عشر': 11,
    'اتناشر': 12,
    'اثنا عشر': 12,
    'خمستاشر': 15,
    'عشرين': 20,
    'تلاتين': 30,
    'ثلاثين': 30,
    'اربعين': 40,
    'خمسين': 50,
    'ستين': 60,
    'سبعين': 70,
    'تمانين': 80,
    'ثمانين': 80,
    'تسعين': 90,
    'ميه': 100,
    'مايه': 100,
    'مائه': 100,
    'ميتين': 200,
    'مائتين': 200,
    'تلتمايه': 300,
    'تلتميه': 300,
    'ثلاثمايه': 300,
    'ربعمايه': 400,
    'ربعميه': 400,
    'اربعمايه': 400,
    'خمسمايه': 500,
    'خمسميه': 500,
    'ستمايه': 600,
    'ستميه': 600,
    'سبعمايه': 700,
    'سبعميه': 700,
    'تمنمايه': 800,
    'تمنميه': 800,
    'ثمانمايه': 800,
    'تسعمايه': 900,
    'تسعميه': 900,
    'الف': 1000,
    'الاف': 1000,
    'الفين': 2000,
    'مليون': 1000000,
  };

  static const Map<String, double> _englishNumeralValues = <String, double>{
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'thirteen': 13,
    'fourteen': 14,
    'fifteen': 15,
    'sixteen': 16,
    'seventeen': 17,
    'eighteen': 18,
    'nineteen': 19,
    'twenty': 20,
    'thirty': 30,
    'forty': 40,
    'fifty': 50,
    'sixty': 60,
    'seventy': 70,
    'eighty': 80,
    'ninety': 90,
    'hundred': 100,
    'thousand': 1000,
    'million': 1000000,
  };
}
