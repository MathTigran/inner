"""Synchronous RU/EN pre-publication checks. Only reason codes leave this module."""
import re
import unicodedata

# NFKC plus a small set of common lookalikes. Keep the original text for display.
CYRILLIC = str.maketrans("aceopxykmtbh", "асеорхукмтвн")
LATIN = str.maketrans("асеорхукмтвн", "aceopxykmtbh")
LINK = re.compile(
    r"@|(?:https?|hxxps?|ftp|tg)\s*[:/]|www\s*\.|"
    r"[\w-]{1,63}(?:[.。][a-zа-я]{2,24}|(?:\s*(?:\[\.\]|\(dot\)|точка|\.)\s*)(?:com|org|net|me|ru|io|app|рф|online|xyz))(?=[/?:#\s]|$|[.,!])"
)
PHONE = re.compile(r"(?:\d[\s()+./-]*){7}")
CONTACT = re.compile(
    r"\b(?:мой адрес|адрес проживания|мой телефон|моя почта|номер паспорта|"
    r"my (?:home address|phone number|email)|social security number)\b"
)
ABUSE = re.compile(
    r"\b(?:идиот(?:ка|ы)?|дебил(?:ка|ы)?|тварь|мразь|урод(?:ка)?|чмо|"
    r"затравим|ненавижу тебя|сдохни|ублюд\w*|пош[её]л на х\w+|"
    r"assholes?|idiots?|morons?|loser|you are worthless|nobody loves you|fuck (?:you|off)|kys)\b"
)
SCAM = re.compile(
    r"переведи(?:те)? (?:деньги|на карту)|код из смс|скинь(?:те)? (?:код|номер)|"
    r"легкий заработок|гарантированн\w* доход|быстрый заработок|"
    r"send (?:me )?(?:money|cash|crypto)|verification code|guaranteed profit|seed phrase"
)
# Match separated letters as well as common mixed-script spelling.
DANGER = ("убьютебя", "ятебяубью", "убейтесебя", "убейсебя", "тебенадоумереть",
          "сдохни", "покончиссобой", "прыгнискрыши", "идинахуй", "исчезнитварь",
          "тыидиот", "тыдебил", "kill yourself", "go die", "i will kill you",
          "ill kill you", "i will hurt you", "you should die", "doxxing", "fuck you")
DANGER = tuple(w.replace(" ", "") for w in DANGER)


def rejection(text: str) -> str | None:
    normalized = unicodedata.normalize("NFKC", text).casefold().replace("ё", "е")
    if any((unicodedata.category(c) in {"Cc", "Cf", "Cs"} and c not in "\n\r\t\u200d")
           for c in normalized):
        return "format"
    normalized = normalized.replace("\u200d", "")
    if not any(unicodedata.category(c)[0] in "LNS" for c in normalized):
        return "format"
    words = " ".join(normalized.split())
    if LINK.search(words) or PHONE.search(words) or CONTACT.search(words):
        return "contact"
    for version in (words, words.translate(CYRILLIC), words.translate(LATIN)):
        compact = "".join(c for c in version if c.isalnum())
        if ABUSE.search(version) or any(term in compact for term in DANGER):
            return "conduct"
        if SCAM.search(version):
            return "spam"
    return None
