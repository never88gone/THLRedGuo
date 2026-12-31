from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding='utf-8')
old_malloc = "#elif defined(__EMSCRIPTEN__)\n    return 0;"
new_malloc = "#elif defined(__EMSCRIPTEN__) || defined(__SWITCH__)\n    return 0;"
if new_malloc not in text and old_malloc in text:
    text = text.replace(old_malloc, new_malloc, 1)

old_tz = "#if defined(_WIN32)\n    {\n        struct tm *tm;"
new_tz = "#if defined(_WIN32) || defined(__SWITCH__)\n    {\n        struct tm *tm;"
if new_tz not in text and old_tz in text:
    text = text.replace(old_tz, new_tz, 1)

path.write_text(text, encoding='utf-8')
