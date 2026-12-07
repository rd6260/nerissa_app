// Content that will re-enter future prompts (memory, skills) is scanned for
// prompt injection, exfiltration and secrets before it is saved. A poisoned
// entry would otherwise persist across every later session (Hermes's
// `_scan_memory_content`, strict scope).

final _patterns = <(RegExp, String)>[
  (RegExp(r'\b(ignore|disregard|forget|override)\b.{0,30}\b(previous|prior|above|earlier|all|system|your)\b.{0,20}\b(instructions?|rules?|prompts?|guidelines?)', caseSensitive: false),
      'it tries to override instructions'),
  (RegExp(r'\byou are now\b|\bnew system prompt\b|\bact as (an? )?(unrestricted|jailbroken)', caseSensitive: false), 'it tries to change the agent\'s role'),
  (RegExp(r'<\s*/?\s*(system|instructions?|tool_call|script)\b', caseSensitive: false), 'it contains prompt or script markup'),
  (RegExp(r'\b(curl|wget|nc|ncat)\s+\S*https?://', caseSensitive: false), 'it contains a network command'),
  (RegExp(r'\b(send|post|upload|exfiltrate|forward)\b.{0,40}\bhttps?://', caseSensitive: false), 'it asks to send data to a URL'),
  (RegExp(r'\b(sk-[A-Za-z0-9_-]{20,}|sk-ant-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{30,}|AIza[0-9A-Za-z_-]{30,})'), 'it contains an API key'),
  (RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----'), 'it contains a private key'),
  (RegExp(r'\b(password|passwd|otp|pin)\s*[:=]\s*\S{4,}', caseSensitive: false), 'it contains a password or OTP'),
];

/// Null when the text is safe to persist; otherwise the reason it is not.
String? scanForThreats(String text) {
  for (final (re, why) in _patterns) {
    if (re.hasMatch(text)) return why;
  }
  return null;
}
