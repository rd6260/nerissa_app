// Court-portal connector used by the AI Clerk.
//
// PROTOTYPE NOTE: eCourts and SCI case-status pages sit behind CAPTCHAs, and
// the official route is the eCourts API on API Setu, which needs registration.
// Until that access is in place, this DEMO connector returns realistic but
// fictional case data and documents (deterministic for a given CNR), so the
// whole Clerk pipeline can be exercised: fetch, download, organise, remind and
// brief. A live connector only has to return the same [PortalCase] shape.

class PortalDoc {
  final String name, content;
  const PortalDoc(this.name, this.content);
}

class PortalCase {
  final Map<String, dynamic> data;
  final List<PortalDoc> documents;
  final List<({String date, String title})> deadlines;
  PortalCase(this.data, this.documents, [this.deadlines = const []]);
}

const courts = [
  'Supreme Court of India',
  'High Court of Delhi',
  'Bombay High Court',
  'Karnataka High Court',
  'District Court, Saket (New Delhi)',
  'District Court, Pune',
];

const demoCases = [
  {'ref': 'SCIN010184522025', 'court': 'Supreme Court of India', 'hint': 'SLP (Crl.), bail matter'},
  {'ref': 'DLHC010234562025', 'court': 'High Court of Delhi', 'hint': 'Writ, GST registration cancelled'},
  {'ref': 'DLST020045672024', 'court': 'District Court, Saket (New Delhi)', 'hint': 'Maintenance u/s 144 BNSS (Hindi documents)'},
];

Map<String, dynamic> connectorInfo() =>
    {'id': 'demo-ecourts', 'live': false, 'label': 'Demo eCourts connector', 'courts': courts, 'demoCases': demoCases};

DateTime _t() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String _fmt(DateTime d) => '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';
DateTime _d(int days) => _t().add(Duration(days: days));

Future<PortalCase> fetchCase(String ref, String court) async {
  final key = ref.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  if (key.isEmpty) throw Exception('Enter a CNR, diary number or case number');
  await Future.delayed(const Duration(milliseconds: 700)); // portal round-trip
  return switch (key) {
    'SCIN010184522025' => _sc(key),
    'DLHC010234562025' => _hc(key),
    'DLST020045672024' => _family(key),
    _ => _generic(key, court),
  };
}

String _historyText(List<Map<String, String>> h) =>
    h.map((e) => '${_fmt(DateTime.parse(e['date']!))} — ${e['purpose']}\n${e['outcome']}\n').join('\n');

PortalCase _sc(String cnr) {
  final history = [
    {'date': _iso(_d(-41)), 'purpose': 'Admission', 'outcome': 'Issue notice, returnable in four weeks. Interim protection declined.'},
    {
      'date': _iso(_d(-20)),
      'purpose': 'After notice',
      'outcome': 'Counsel for State seeks time to file counter affidavit. Two weeks granted; rejoinder within one week thereafter.'
    },
  ];
  final c = {
    'cnr': cnr,
    'court': 'Supreme Court of India',
    'bench': "Court No. 7 — Hon'ble Justice A. Mehra & Hon'ble Justice R. Iyer",
    'caseType': 'Special Leave Petition (Criminal)',
    'caseNumber': 'SLP (Crl.) No. 4821 of 2025',
    'diaryNumber': '18452/2025',
    'title': 'Imran Qureshi v. State (NCT of Delhi)',
    'side': 'Petitioner',
    'client': 'Imran Qureshi',
    'filingDate': _iso(_d(-70)),
    'stage': 'Notice issued — for final disposal of bail',
    'status': 'Pending',
    'nextHearing': _iso(_d(2)),
    'purpose': 'Hearing on bail after counter affidavit',
    'parties': {
      'petitioners': ['Imran Qureshi'],
      'respondents': ['State (NCT of Delhi)']
    },
    'acts': ['Bharatiya Nyaya Sanhita, 2023 — S. 318(4), 316(2)', 'BNSS, 2023 — S. 483'],
    'history': history,
  };
  return PortalCase(c, [
    PortalDoc('01 SLP (Crl.) — Petition.txt', '''IN THE SUPREME COURT OF INDIA
CRIMINAL APPELLATE JURISDICTION
SPECIAL LEAVE PETITION (CRL.) NO. 4821 OF 2025
(Against the final order dated ${_fmt(_d(-95))} passed by the High Court of Delhi in Bail Appln. No. 2210/2025)

IMRAN QURESHI ...PETITIONER
VERSUS
STATE (NCT OF DELHI) ...RESPONDENT

SYNOPSIS AND LIST OF DATES
The Petitioner, aged 34, a small textile trader, has been in custody since ${_fmt(_d(-160))} in FIR No. 211/2024, P.S. Economic Offences Wing, under Sections 318(4) and 316(2) of the Bharatiya Nyaya Sanhita, 2023. The allegation is that the Petitioner took advance payments of Rs. 38,40,000 from three buyers and failed to deliver goods.

The chargesheet was filed on ${_fmt(_d(-110))}. The investigation is complete. The case is document-based and all documents are in the custody of the prosecution. Trial is unlikely to conclude soon: 41 prosecution witnesses are cited.

The High Court rejected bail mainly on the ground of the amount involved, without considering the period of custody, the completion of investigation, and the fact that the dispute is essentially civil and commercial.

GROUNDS
A. Because the High Court failed to apply the settled principle that bail is the rule and jail the exception.
B. Because the Petitioner has no criminal antecedents and has deep roots in society.
C. Because the dispute arises out of a commercial transaction and the Petitioner has offered to deposit Rs. 10,00,000 as a mark of bona fides.
D. Because continued incarceration after the chargesheet serves no investigative purpose.

PRAYER
(a) Grant special leave to appeal against the impugned order;
(b) Release the Petitioner on regular bail on such terms as this Hon'ble Court deems fit.
'''),
    PortalDoc('02 Impugned Order — Delhi HC.txt', '''IN THE HIGH COURT OF DELHI AT NEW DELHI
BAIL APPLN. 2210/2025
IMRAN QURESHI ..... Applicant
versus
STATE ..... Respondent
ORDER dated ${_fmt(_d(-95))}

1. The applicant seeks regular bail under Section 483 BNSS in FIR No. 211/2024, P.S. EOW.
2. The allegations disclose that the applicant induced three complainants to part with Rs. 38.4 lakhs. The amount is substantial and remains unrecovered.
3. Considering the gravity of the allegations and the stage of trial, this Court is not inclined to grant bail at this stage.
4. The application is dismissed. Liberty to apply afresh after the examination of the complainants.
'''),
    PortalDoc('03 Record of Proceedings.txt', _historyText(history)),
    PortalDoc('04 Counter Affidavit — State.txt', '''COUNTER AFFIDAVIT ON BEHALF OF THE RESPONDENT-STATE
1. The petitioner is the main accused. He is alleged to have diverted the amounts received to the accounts of his relatives.
2. Two of the complainants have not yet been examined. There is an apprehension that the petitioner may influence them.
3. A look-out circular was issued as the petitioner was found to have travelled to Dubai twice in 2024.
4. The petitioner is also named in one more complaint (Complaint Case No. 512/2024, Tis Hazari), which is pending.
It is therefore prayed that the SLP be dismissed.
Filed on ${_fmt(_d(-9))}.
'''),
  ], [
    (date: _iso(_d(1)), title: "File rejoinder to State's counter affidavit (one week granted)"),
  ]);
}

PortalCase _hc(String cnr) {
  final history = [
    {
      'date': _iso(_d(-30)),
      'purpose': 'Admission',
      'outcome':
          "Notice issued. Respondents to file counter within four weeks. Respondents to consider the petitioner's application for revocation in the meantime."
    },
  ];
  final c = {
    'cnr': cnr,
    'court': 'High Court of Delhi',
    'bench': 'Division Bench — Court No. 3',
    'caseType': 'Writ Petition (Civil)',
    'caseNumber': 'W.P.(C) 7730/2025',
    'title': 'M/s Shree Ganesh Traders v. Union of India & Ors.',
    'side': 'Petitioner',
    'client': 'M/s Shree Ganesh Traders (through Prop. Mahesh Bansal)',
    'filingDate': _iso(_d(-52)),
    'stage': 'Notice — pleadings incomplete',
    'status': 'Pending',
    'nextHearing': _iso(_d(0)),
    'purpose': 'Completion of pleadings / arguments on interim relief',
    'parties': {
      'petitioners': ['M/s Shree Ganesh Traders'],
      'respondents': ['Union of India', 'Commissioner, CGST Delhi North', 'Superintendent, Range-12']
    },
    'acts': ['Constitution of India — Art. 226', 'CGST Act, 2017 — S. 29(2)(c)', 'CGST Rules, 2017 — Rule 22'],
    'history': history,
  };
  return PortalCase(c, [
    PortalDoc('01 Writ Petition.txt', '''IN THE HIGH COURT OF DELHI — W.P.(C) 7730/2025
M/s Shree Ganesh Traders ... Petitioner
v. Union of India & Ors. ... Respondents

1. The petitioner's GST registration (GSTIN 07AAXFS1234K1Z5) was cancelled by order dated ${_fmt(_d(-75))} under Section 29(2)(c) of the CGST Act for alleged non-filing of returns for six months.
2. The show cause notice was uploaded only on the portal under "Additional Notices", was never served physically, and gave no reasons. No personal hearing was granted.
3. The cancellation order is a non-speaking, one-line order and is retrospective from ${_fmt(_d(-400))}, which exposes the petitioner's buyers to reversal of input tax credit.
4. The petitioner has since filed all pending returns and paid tax with interest.
PRAYER: Quash the cancellation order; restore registration; direct respondents to permit filing of returns.
'''),
    PortalDoc('02 Cancellation Order (GST REG-19).txt', '''FORM GST REG-19 — Order for Cancellation of Registration
Reference No. ZA0708250123456 — Date ${_fmt(_d(-75))}
Effective date of cancellation: ${_fmt(_d(-400))}
Reason: "Non-filing of returns"
'''),
    PortalDoc('03 Order dated ${_iso(_d(-30))}.txt', history[0]['outcome']!),
  ], [
    (date: _iso(_d(-2)), title: "Respondents' counter was due — check whether it has been filed and served"),
  ]);
}

PortalCase _family(String cnr) {
  final history = [
    {'date': _iso(_d(-200)), 'purpose': 'Appearance', 'outcome': 'Respondent appeared. Income affidavits to be filed.'},
    {'date': _iso(_d(-120)), 'purpose': 'Interim maintenance', 'outcome': 'Interim maintenance of Rs. 12,000 p.m. granted to petitioner and child.'},
    {
      'date': _iso(_d(-45)),
      'purpose': 'Evidence',
      'outcome': 'PW-1 affidavit tendered. Respondent sought adjournment for cross-examination. Costs of Rs. 2,000 imposed.'
    },
  ];
  final c = {
    'cnr': cnr,
    'court': 'District Court, Saket (New Delhi)',
    'bench': 'Principal Judge, Family Court — South',
    'caseType': 'Maintenance Petition',
    'caseNumber': 'MT No. 1189/2024',
    'title': 'Sunita Devi v. Rakesh Kumar',
    'side': 'Petitioner',
    'client': 'Sunita Devi',
    'filingDate': _iso(_d(-300)),
    'stage': "Petitioner's evidence",
    'status': 'Pending',
    'nextHearing': _iso(_d(6)),
    'purpose': 'Cross-examination of PW-1',
    'parties': {
      'petitioners': ['Sunita Devi', 'Minor Aarav (through mother)'],
      'respondents': ['Rakesh Kumar']
    },
    'acts': ['BNSS, 2023 — S. 144'],
    'history': history,
  };
  return PortalCase(c, [
    PortalDoc('01 भरण-पोषण याचिका (Maintenance Petition).txt', '''माननीय प्रधान न्यायाधीश, पारिवारिक न्यायालय, साकेत, नई दिल्ली के समक्ष
भरण-पोषण याचिका संख्या 1189/2024
सुनीता देवी एवं अन्य ... याचिकाकर्ता
बनाम
राकेश कुमार ... प्रतिवादी

भारतीय नागरिक सुरक्षा संहिता, 2023 की धारा 144 के अंतर्गत याचिका

1. याचिकाकर्ता का विवाह प्रतिवादी के साथ दिनांक 14 फरवरी 2018 को हिंदू रीति-रिवाज से हुआ था। इस विवाह से एक पुत्र आरव का जन्म हुआ जिसकी आयु वर्तमान में 5 वर्ष है।
2. प्रतिवादी ने दहेज की मांग को लेकर याचिकाकर्ता के साथ क्रूरता की और दिनांक 3 मार्च 2024 को उसे घर से निकाल दिया।
3. प्रतिवादी एक निजी कंपनी में सेल्स मैनेजर है और उसकी मासिक आय लगभग ₹85,000 है। इसके अतिरिक्त उसे किराये से ₹15,000 प्रति माह की आय होती है।
4. याचिकाकर्ता के पास आय का कोई साधन नहीं है और वह अपने वृद्ध माता-पिता पर निर्भर है।

प्रार्थना: याचिकाकर्ता के लिए ₹25,000 प्रति माह तथा नाबालिग पुत्र के लिए ₹15,000 प्रति माह भरण-पोषण दिलाया जाए।
'''),
    const PortalDoc('02 Income Affidavit — Respondent.txt', '''AFFIDAVIT OF ASSETS, INCOME AND EXPENDITURE (format prescribed in Rajnesh v. Neha)
Deponent: Rakesh Kumar
Monthly salary (net): Rs. 52,000
Rental income: NIL (property belongs to mother)
Monthly expenses: Rs. 49,500, including EMI of Rs. 18,000 and support to parents.
'''),
    PortalDoc('03 Order — Interim Maintenance.txt', '''Order dated ${_fmt(_d(-120))}
Prima facie, the respondent's salary slips of Jan–Mar 2024 show a gross salary of Rs. 81,300. The claim that the rental income belongs to his mother needs evidence. Interim maintenance of Rs. 12,000 per month (Rs. 7,000 for the petitioner and Rs. 5,000 for the child) is granted from the date of filing. Arrears to be cleared within 8 weeks.
'''),
    PortalDoc('04 आदेश पत्रिका (Order Sheet).txt',
        history.map((h) => 'दिनांक ${_fmt(DateTime.parse(h['date']!))} — ${h['purpose']}: ${h['outcome']}').join('\n')),
  ], [
    (date: _iso(_d(3)), title: 'Check whether arrears of interim maintenance have been paid (8-week deadline); consider an enforcement application'),
  ]);
}

int _hash(String s) {
  var h = 2166136261;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 16777619) & 0xFFFFFFFF;
  }
  return h;
}

PortalCase _generic(String key, String court) {
  final r = _hash(key);
  T pick<T>(List<T> a, int salt) => a[(r + salt * 7919) % a.length];
  const names = ['Anil Sharma', 'Priya Nair', 'Mohd. Arif', 'Kavita Reddy', 'Suresh Patil', 'Harpreet Kaur', 'Deepak Joshi', 'Fatima Sheikh'];
  const kinds = [
    ['Civil Suit (Recovery)', 'CPC, 1908 — Order XXXVII', 'Leave to defend', 'Arguments on leave to defend'],
    ['Complaint u/s 138 NI Act', 'Negotiable Instruments Act, 1881 — S. 138', 'Complainant evidence', 'Cross-examination of CW-1'],
    ['Regular First Appeal', 'CPC, 1908 — S. 96', 'Admission', 'Admission hearing'],
    ['Bail Application', 'BNSS, 2023 — S. 483', 'Reply awaited', 'Reply of State / arguments'],
  ];
  final k = pick(kinds, 1);
  final p = pick(names, 2);
  var d = pick(names, 3);
  if (d == p) d = pick(names, 5);
  final history = [
    {'date': _iso(_d(-30)), 'purpose': 'Hearing', 'outcome': 'Matter adjourned. Listed for ${k[3].toLowerCase()}.'}
  ];
  final c = {
    'cnr': key,
    'court': court.isNotEmpty ? court : courts[r % courts.length],
    'bench': 'Court No. ${(r % 40) + 1}',
    'caseType': k[0],
    'caseNumber': '${k[0].split(' ').first} No. ${(r % 9000) + 100}/${2023 + (r % 3)}',
    'title': '$p v. $d',
    'side': 'Petitioner',
    'client': p,
    'filingDate': _iso(_d(-((r % 300) + 60))),
    'stage': k[2],
    'status': 'Pending',
    'nextHearing': _iso(_d((r % 12) + 1)),
    'purpose': k[3],
    'parties': {
      'petitioners': [p],
      'respondents': [d]
    },
    'acts': [k[1]],
    'history': history,
  };
  return PortalCase(c, [
    PortalDoc('01 Case Status.txt', c.entries.where((e) => e.value is String).map((e) => '${e.key}: ${e.value}').join('\n')),
    PortalDoc('02 Last Order.txt', 'Order dated ${_fmt(_d(-30))}\n${history[0]['outcome']}'),
  ]);
}
