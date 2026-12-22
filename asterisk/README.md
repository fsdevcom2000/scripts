# Asterisk Extension Manager

[English](https://www.google.com/search?q=%23english) | [Русский](https://www.google.com/search?q=%23%D1%80%D1%83%D1%81%D1%81%D0%BA%D0%B8%D0%B9)

## English

Interactive Bash script to manage internal PJSIP extensions (`1000–1099`) in Asterisk with automatic config backups and reloads.

### Features

- List existing extensions with display names (`NAME_<num>` in `[globals]` or `callerid` fallback).
    
- Add extensions (`1000–1099`) with optional `openssl` password generation (48-hex-char / 24-byte random) and `pjsip show endpoint` verification.
    
- Rename extensions, change passwords (min 12 chars), and delete extensions.
    
- Back up `pjsip.conf` and `extensions.conf` before every change (`*.bak-<timestamp>-<pid>`).
    
- Reload `res_pjsip.so` and the dialplan automatically.
    

### Requirements

- Writable `/etc/asterisk/pjsip.conf` and `/etc/asterisk/extensions.conf` (or custom `AST_DIR`).
    
- `pjsip.conf`: `[phone-template](!)` template.
    
- `extensions.conf`: `[globals]` section and an `exten => _10...,1,` pattern.
    

### Usage

Bash

```shell
sudo bash add-ext.sh
# Optional custom config directory:
sudo AST_DIR=/custom/asterisk/dir bash add-ext.sh
```

Edit `DOMAIN="pbx.example.com"` at the top of the script before production use. Phone provisioning output assumes TLS (port 5061) and SRTP; new endpoints default to `language = ru_RU_f_IvrvoiceRU` and `max_contacts = 3`.

### Caveats

- **Delete behavior:** `delete_number` sets `skip` on `[<num>]` / `[<num>-auth]` header lines and only clears `skip` on subsequent section headers (`!skip || h ~ /^;/`), so body lines of removed sections are currently skipped until the next section.
    
- **Rename behavior:** `rename_number` appends `callerid` after `[<num>](!)` or `type = endpoint` lines matching inside the section, which may duplicate if both match.
    

## Русский

Интерактивный Bash-скрипт для управления внутренними номерами PJSIP (`1000–1099`) в Asterisk с бэкапами конфигов и перезагрузкой.

### Возможности

- Вывод списка номеров и отображаемых имён (`NAME_<номер>` из `[globals]` или `callerid` как запасной вариант).
    
- Добавление номеров (`1000–1099`), генерация пароля через `openssl` (48 hex-символов) и проверка через `pjsip show endpoint`.
    
- Переименование, смена пароля (от 12 символов) и удаление номеров.
    
- Резервные копии `pjsip.conf` и `extensions.conf` перед правками (`*.bak-<timestamp>-<pid>`).
    
- Автоматическая перезагрузка `res_pjsip.so` и план набора (dialplan).
    

### Требования

- Права на запись в `/etc/asterisk/pjsip.conf` и `/etc/asterisk/extensions.conf` (или свой `AST_DIR`).
    
- В `pjsip.conf`: шаблон `[phone-template](!)`.
    
- В `extensions.conf`: секция `[globals]` и правило `exten => _10...,1,`.
    

### Запуск

Bash

```shell
sudo bash add-ext.sh
# Своя директория конфигов:
sudo AST_DIR=/custom/asterisk/dir bash add-ext.sh
```

Перед запуском поменяйте `DOMAIN="pbx.example.com"` в начале скрипта. В выводе для телефона указаны TLS (порт 5061) и SRTP; по умолчанию задаются `language = ru_RU_f_IvrvoiceRU` и `max_contacts = 3`.

### Нюансы

- **Удаление:** в `delete_number` флаг `skip` взводится на заголовках `[<номер>]` / `[<номер>-auth]` и сбрасывается только на следующем заголовке секции (`!skip || h ~ /^;/`), поэтому строки внутри удаляемых блоков отбрасываются до следующей секции.
    
- **Переименование:** в `rename_number` строка `callerid` дописывается после `[<номер>](!)` или `type = endpoint` внутри секции - при совпадении обоих условий возможен дубль.
