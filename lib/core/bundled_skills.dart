// Skills Nerissa ships with. They are starting points: the learning loop
// patches them as it learns how this advocate works.

class BundledSkill {
  final String name, markdown;
  const BundledSkill(this.name, this.markdown);
}

const bundledSkills = [
  BundledSkill('drafting-house-style', '''---
name: drafting-house-style
description: The advocate's own drafting conventions (format, tone, phrasing, cause titles). Load before drafting ANY document or letter.
origin: bundled
---

# Drafting house style

## When to use
Every draft: pleadings, applications, notices, letters and emails. Task-specific skills (bail-applications, legal-notices) add to this one; where they conflict, this skill wins because it records the advocate's own preferences.

## Format
- Cause title centred and in capitals, then the case number line, then parties with their array (Petitioner/Respondent) on the right.
- Numbered paragraphs, one proposition each. Sub-paragraphs as (a), (b), (c).
- Dates as "14 February 2018". Amounts as "Rs. 38,40,000/- (Rupees Thirty-Eight Lakh Forty Thousand only)" on first use.
- End court documents with the prayer, then "AND FOR THIS ACT OF KINDNESS, THE PETITIONER AS IN DUTY BOUND SHALL EVER PRAY.", place and date on the left, and counsel's signature block on the right.

## Tone
- Formal and respectful to the court ("this Hon'ble Court"). Never argumentative about the opposite side's counsel.
- Short sentences. Facts first, then grounds, then prayer.

## Pitfalls
- Never invent facts, dates or numbers: use [PLACEHOLDER] in capitals.
- Cite the BNS/BNSS/BSA provision, with the old IPC/CrPC/Evidence Act equivalent in brackets the first time.

## Learned preferences
(The learning loop adds the advocate's corrections here.)
'''),
  BundledSkill('bail-applications', '''---
name: bail-applications
description: Drafting regular, anticipatory and default bail applications under the BNSS, and bail SLPs. Load for any bail matter.
origin: bundled
---

# Bail applications

## Which provision
- Regular bail before a Magistrate: S. 480 BNSS (old S. 437 CrPC).
- Regular bail before Sessions Court / High Court: S. 483 BNSS (old S. 439).
- Anticipatory bail: S. 482 BNSS (old S. 438).
- Default bail when the chargesheet is not filed in time: S. 187(3) BNSS (old S. 167(2)); 60 or 90 days depending on the punishment.
- Undertrial detained for half the maximum sentence: S. 479 BNSS (old S. 436A).

## Procedure
1. Read the FIR, the arrest memo, the remand orders and any previous bail order. Note the date of arrest and the custody period to date.
2. List the triple test (flight risk, tampering with evidence, influencing witnesses) and answer each with facts.
3. Grounds, strongest first: custody period; investigation complete / chargesheet filed; parity with co-accused already on bail; no antecedents; roots in society (family, property, employment); the case is documentary; the dispute is civil in nature (economic offences).
4. Mention every earlier bail application and its outcome. Suppression is fatal.
5. Offer conditions: surety, passport deposit, reporting to the police station, deposit of an amount where the case is about money.

## Pitfalls
- Before relying on parity, check that the co-accused's role is genuinely comparable; courts reject parity where roles differ.
- In an SLP against a bail rejection, annex the impugned order and state the custody period on the first page of the synopsis.
'''),
  BundledSkill('legal-notices', '''---
name: legal-notices
description: Drafting legal notices, especially cheque-bounce notices under S.138 NI Act, and replies to notices. Load for any notice or reply.
origin: bundled
---

# Legal notices

## S. 138 Negotiable Instruments Act (cheque dishonour)
1. The notice must be sent within 30 days of receiving the bank's return memo.
2. Demand payment of the cheque amount within 15 days of receipt of the notice. Demand only the cheque amount as the principal demand; interest and costs, if claimed, go separately.
3. State: the cheque number, date, amount, bank, the liability it discharged, the date of presentation, the date and reason of dishonour.
4. The cause of action arises when the 15 days expire without payment; the complaint must be filed within one month after that (S. 142).
5. Send by registered post AD and speed post, and keep the tracking reports. Email or WhatsApp in addition where the address is uncertain.

## General notices
- Who, on whose instructions, the facts in numbered paragraphs, the demand, the time to comply, and the consequence.
- Keep a copy for the office and note the dispatch date as a task.

## Pitfalls
- Wrong or incomplete address defeats service. Use every known address.
'''),
  BundledSkill('case-brief-preparation', '''---
name: case-brief-preparation
description: How the AI Clerk reads a case file and writes the case brief, the key dates and the hearing checklist. Load when preparing or refreshing a brief.
origin: bundled
---

# Case brief preparation

## Procedure
1. List every file in documents/. Read all of them, including those in Hindi or other languages; translate key passages.
2. Build the chronology from the documents, not from the portal summary. Where they differ, flag it.
3. Separate what the court has DIRECTED (with deadline) from what parties have merely ARGUED.
4. Every fact carries its source file in [brackets].
5. End with a checklist for the next hearing: compliance due, documents to carry, points to argue, questions for the client.

## Pitfalls
- Interim orders often carry compliance deadlines (deposit, arrears, filing of replies). Always compute the date and report it as a key date.
'''),
  BundledSkill('indian-legal-research', '''---
name: indian-legal-research
description: Method for researching Indian case law and statutes with verified citations. Load for every research question.
origin: bundled
---

# Indian legal research

## Procedure
1. Restate the question as a legal issue with the provision involved (new code and old equivalent).
2. Search primary sources first: indiankanoon.org, sci.gov.in, High Court sites, indiacode.nic.in. Use LiveLaw / Bar & Bench only to find recent judgments, then open the judgment itself.
3. Open every judgment you cite. Note the bench strength: a larger bench binds a smaller one.
4. Check whether the authority is still good law (overruled, distinguished, or the statute amended).
5. Answer first, then the analysis with [n] citations, then the gaps.

## Citation format
- Case Name v. Case Name, (Year) Volume SCC Page, or the neutral citation (e.g. 2024 INSC 123), with the court and bench strength.

## Pitfalls
- A secondary article is not authority. If the primary text could not be opened, say so plainly.
'''),
  BundledSkill('client-communication', '''---
name: client-communication
description: Writing emails, letters and updates to clients in plain language. Load for any client-facing message.
origin: bundled
---

# Client communication

## Rules
- Plain language. Explain what happened, what it means for the client, and what they must do, in that order.
- Give dates with weekday ("Thursday, 10 December 2026") and say whether the client must attend.
- Ask questions as a short numbered list so the client can answer point by point.
- Never promise an outcome. Never share another client's information.
- If the client prefers Hindi or another language (see the advocate's memory), write in that language.
'''),
];
