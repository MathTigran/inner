"""Private operator console. Use through an interactive SSH TTY only."""
import os
import re
import sys
import unicodedata

from community import database
from review import review


def plain(text):
    return "".join(ch if ch == "\n" or not unicodedata.category(ch).startswith("C")
                   else " " for ch in text)


def warnings(text):
    """Review hints only. Never publish or reject solely on a keyword match."""
    text = unicodedata.normalize("NFKC", text).casefold()
    alerts = []
    if any(unicodedata.bidirectional(c) in {"LRE", "RLE", "LRO", "RLO", "PDF", "LRI", "RLI", "FSI", "PDI"} for c in text):
        alerts.append("скрытая смена направления текста")
    cleaned = "".join(c for c in text if unicodedata.category(c) != "Cf")
    checks = [
        ("контакт или личный идентификатор", r"@[\w.]{2,}|(?:\d[\s().+-]*){7,}"),
        ("ссылка или переход вне приложения", r"(?:https?://|www\.|[\w-]+\.(?:com|ru|me|org|net|online|рф|io|app|link|xyz)\b)"),
        ("деньги или коды доступа", r"переведи(?:те)? (?:деньги|на карту)|код из смс|send money|verification code"),
        ("угроза, травля или опасный призыв", r"убью|убей себя|сдохни|затравим|kill yourself|i.ll kill you|doxxing"),
    ]
    for label, pattern in checks:
        if re.search(pattern, cleaned):
            alerts.append(label)
    return alerts


def confirm_approval(text, flagged):
    alerts = warnings(text)
    if flagged:
        alerts.append("жалоба читателя")
    if alerts:
        print("Проверьте вручную — " + ", ".join(alerts))
    print("Проверьте приватность, угрозы, травлю, опасные инструкции и спам. "
          "Если сомневаетесь, оставьте на проверке.")
    expected = "REVIEWED" if alerts else "YES"
    return input("Для публикации введите " + expected + " > ") == expected


def main():
    if not sys.stdin.isatty() or not sys.stdout.isatty():
        sys.exit("Open a private interactive SSH terminal.")
    if os.environ.get("COMMUNITY_DB") != "/var/lib/theinner-community/community.sqlite":
        sys.exit("Unexpected database.")
    with database() as db:
        ids = [row[0] for row in db.execute(
            "SELECT id FROM reports UNION ALL SELECT id FROM pending WHERE id NOT IN (SELECT id FROM reports) LIMIT 100")]
    if not ids:
        print("Очередь пуста.")
        return
    for identifier in ids:
        with database() as db:
            row = db.execute("""
                SELECT m.text, m.parent, r.id IS NOT NULL AS flagged
                FROM messages m LEFT JOIN reports r ON r.id=m.id
                LEFT JOIN pending p ON p.id=m.id
                WHERE m.id=? AND (p.id IS NOT NULL OR r.id IS NOT NULL)
            """, (identifier,)).fetchone()
        if row is None:
            continue
        print("\n" + ("Комментарий" if row["parent"] else "Публикация")
              + (" · есть жалоба" if row["flagged"] else " · новая"))
        print("────────\n" + plain(row["text"]) + "\n────────")
        answer = input("a — одобрить, d — удалить, Enter — пропустить, q — выйти > ").strip()
        if answer == "q":
            return
        if answer == "a" and confirm_approval(row["text"], row["flagged"]):
            review("approve", identifier)
        if answer == "d" and input("Удалить вместе с ответами? Введите DELETE > ") == "DELETE":
            review("remove", identifier)


if __name__ == "__main__":
    main()
