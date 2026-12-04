#!/bin/sh
# Обновляет Data.lua: скачивает таблицы классов WhatsTraining для клиента Forever и пересобирает файл.
# Запуск: dev/update-data.sh <пустая папка для скачанных таблиц>
set -e
cd "$(dirname "$0")/.."
tmp=${1:?нужна пустая папка для скачанных таблиц}
mkdir -p "$tmp"
for c in Druid Hunter Mage Paladin Priest Rogue Shaman Warlock Warrior; do
    curl -fsS -m 30 -o "$tmp/$c.lua" "https://raw.githubusercontent.com/fusionpit/WhatsTraining/master/Classes/Camelot/$c.lua"
done
python3 -I dev/gen_data.py "$tmp"
