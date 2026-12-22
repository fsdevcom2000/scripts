#!/usr/bin/env bash
# Manage Asterisk internal extensions. Run: sudo bash add-ext.sh
set -euo pipefail

DIR="${AST_DIR:-/etc/asterisk}"
PJSIP="$DIR/pjsip.conf"
EXT="$DIR/extensions.conf"
DOMAIN="pbx.example.com"

die() { echo "Error: $*" >&2; exit 1; }

[[ -w $PJSIP && -w $EXT ]] || die "no access to configs, run with sudo"
grep -q '^\[phone-template\](!)' "$PJSIP" || die "no [phone-template] template in pjsip.conf"
grep -q '^\[globals\]' "$EXT" || die "no [globals] section in extensions.conf"
grep -Eq '^exten => _10[^,]*,1,' "$EXT" || die "no exten => _10... rule in extensions.conf"

exists() {
    grep -Eq "^[[:space:]]*\[$1(-auth)?\]" "$PJSIP" ||
    grep -Eq "^[[:space:]]*NAME_$1[[:space:]]*=" "$EXT"
}

# Name is taken from [globals], otherwise from callerid in pjsip.conf
get_name() {
    local n
    n=$(sed -n "s/^[[:space:]]*NAME_$1[[:space:]]*=[[:space:]]*//p" "$EXT" | tail -n 1)

    if [[ -z $n ]]; then
        n=$(awk -v s="[$1]" '
            /^\[/ { in_s = (index($0, s) == 1) }
            in_s && /^[[:space:]]*callerid[[:space:]]*=/ {
                sub(/^[^=]*=[[:space:]]*/, "")
                sub(/[[:space:]]*<.*$/, "")
                gsub(/"/, "")
                print
                exit
            }' "$PJSIP")
    fi

    echo "${n:-(no name)}"
}

numbers() {
    grep -Eo '^\[10[0-9]{2}\]' "$PJSIP" | tr -d '[]' | sort -u
}

list_numbers() {
    local n
    echo
    echo "Current extensions:"
    for n in $(numbers); do
        echo "  $n  $(get_name "$n")"
    done
    echo
}

backup() {
    STAMP=$(date +%Y%m%d-%H%M%S)-$$
    cp -p "$PJSIP" "$PJSIP.bak-$STAMP"
    cp -p "$EXT" "$EXT.bak-$STAMP"
}

reload_asterisk() {
    asterisk -rx "module reload res_pjsip.so"
    asterisk -rx "dialplan reload"
    sleep 2
}

ask_name() {
    local bad_name='["$;<>{}\\,]|\[|\]'

    while true; do
        read -rp "Display name (shown on incoming calls): " NAME
        [[ -n $NAME && ! $NAME =~ $bad_name ]] && return 0
        echo 'The name cannot be empty or contain: " $ ; < > { } [ ] \ ,'
    done
}

rename_number() {
    local NUM NAME OK TMP

    read -rp "Extension to rename (press Enter to cancel): " NUM
    [[ -n $NUM ]] || return 0

    [[ $NUM =~ ^10[0-9]{2}$ ]] && exists "$NUM" || {
        echo "Extension not found"
        return 0
    }

    echo "Current display name: $(get_name "$NUM")"
    ask_name

    read -rp "Rename extension $NUM to \"$NAME\"? [y/N]: " OK
    [[ $OK == [yY] ]] || {
        echo "Cancelled"
        return 0
    }

    backup
    TMP=$(mktemp)

    LINE="callerid = \"$NAME\" <$NUM>" awk -v s="[$NUM]" '
        {
            h = $0
            sub(/^[[:space:]]*/, "", h)
        }

        h ~ /^\[/ { in_s = (index(h, s) == 1) }

        in_s && h ~ /^callerid[[:space:]]*=/ { next }

        { print }

        in_s && (h ~ /^\[[0-9]+\]\(!\)/ || h ~ /^type[[:space:]]*=[[:space:]]*endpoint/) {
            print ENVIRON["LINE"]
        }
    ' "$PJSIP" > "$TMP"

    cat "$TMP" > "$PJSIP"

    LINE="NAME_$NUM=$NAME" awk -v re="^[[:space:]]*NAME_$NUM[[:space:]]*=" '
        $0 ~ re { next }
        { print }
        /^\[globals\]/ { print ENVIRON["LINE"] }
    ' "$EXT" > "$TMP"

    cat "$TMP" > "$EXT"
    rm -f "$TMP"

    reload_asterisk
    echo "Extension $NUM renamed to \"$NAME\". Backups: *.bak-$STAMP"
}

add_number() {
    local NUM NAME PASS PASS2 OK TMP

    while true; do
        read -rp "New extension (1000-1099): " NUM

        [[ $NUM =~ ^10[0-9]{2}$ ]] || {
            echo "Please enter a number from 1000 to 1099"
            continue
        }

        exists "$NUM" && {
            echo "Extension $NUM already exists"
            continue
        }

        break
    done

    ask_name

    while true; do
        read -rsp "Password (leave empty to generate): " PASS
        echo

        if [[ -z $PASS ]]; then
            PASS=$(openssl rand -hex 24)
            break
        fi

        [[ ${#PASS} -ge 12 ]] || {
            echo "Password must be at least 12 characters"
            continue
        }

        [[ ! $PASS =~ [[:space:]\;\\] ]] || {
            echo "Password must not contain spaces, semicolons or backslashes"
            continue
        }

        read -rsp "Confirm password: " PASS2
        echo

        [[ $PASS == "$PASS2" ]] && break
        echo "Passwords do not match"
    done

    read -rp "Add extension $NUM ($NAME)? [y/N]: " OK
    [[ $OK == [yY] ]] || {
        echo "Cancelled"
        return 0
    }

    backup

    cat >> "$PJSIP" <<CONF

[$NUM](phone-template)
callerid = "$NAME" <$NUM>
from_domain = $DOMAIN
language = ru_RU_f_IvrvoiceRU
auth = $NUM-auth
aors = $NUM

[$NUM-auth]
type = auth
auth_type = userpass
username = $NUM
password = $PASS

[$NUM]
type = aor
max_contacts = 3
remove_existing = yes
qualify_frequency = 60
maximum_expiration = 3600
CONF

    # Name in [globals] and shared number template 1000-1099
    TMP=$(mktemp)

    LINE="NAME_$NUM=$NAME" awk '
        {
            sub(/^exten => _10[^,]*,1,/, "exten => _10XX,1,")
            print
        }
        /^\[globals\]/ { print ENVIRON["LINE"] }
    ' "$EXT" > "$TMP"

    cat "$TMP" > "$EXT"
    rm -f "$TMP"

    reload_asterisk

    if asterisk -rx "pjsip show endpoint $NUM" | grep -q "Endpoint:"; then
        echo
        echo "Done. Phone configuration:"
        echo "  Username:  $NUM"
        echo "  Password:  $PASS"
        echo "  Domain:    $DOMAIN, port 5061"
        echo "  Transport: TLS, media: SRTP"
    else
        echo "Asterisk does not recognize extension $NUM. Config backups: *.bak-$STAMP" >&2
        return 1
    fi
}

# Change password of existing subscriber
change_password() {
    local NUM PASS PASS2 OK TMP

    read -rp "Extension to change password (press Enter to cancel): " NUM
    [[ -n $NUM ]] || return 0

    [[ $NUM =~ ^10[0-9]{2}$ ]] && exists "$NUM" || {
        echo "Extension not found"
        return 0
    }

    grep -Eq "^[[:space:]]*\[$NUM-auth\][[:space:]]*$" "$PJSIP" || {
        echo "Section [$NUM-auth] not found in pjsip.conf"
        return 1
    }

    while true; do
        read -rsp "New password: " PASS
        echo

        [[ ${#PASS} -ge 12 ]] || {
            echo "Password must be at least 12 characters"
            continue
        }

        [[ ! $PASS =~ [[:space:]\;\\] ]] || {
            echo "Password must not contain spaces, semicolons or backslashes"
            continue
        }

        read -rsp "Confirm password: " PASS2
        echo

        [[ $PASS == "$PASS2" ]] && break
        echo "Passwords do not match"
    done

    read -rp "Change password for extension $NUM? [y/N]: " OK
    [[ $OK == [yY] ]] || {
        echo "Cancelled"
        return 0
    }

    backup
    TMP=$(mktemp)

    NEWPASS="$PASS" awk -v section="[$NUM-auth]" '
        {
            h = $0
            sub(/^[[:space:]]*/, "", h)
            sub(/[[:space:]]*$/, "", h)

            if (h ~ /^\[/) {
                if (in_auth && !updated) {
                    print "password = " ENVIRON["NEWPASS"]
                    updated = 1
                }

                in_auth = (h == section)
            }

            if (in_auth && $0 ~ /^[[:space:]]*password[[:space:]]*=/) {
                print "password = " ENVIRON["NEWPASS"]
                updated = 1
                next
            }

            print
        }

        END {
            if (in_auth && !updated) {
                print "password = " ENVIRON["NEWPASS"]
                updated = 1
            }

            if (!updated)
                exit 1
        }
    ' "$PJSIP" > "$TMP" || {
        rm -f "$TMP"
        echo "Password change failed. Original config unchanged."
        return 1
    }

    cat "$TMP" > "$PJSIP"
    rm -f "$TMP"

    reload_asterisk

    echo
    echo "Password for extension $NUM has been changed."
    echo "Config backups: *.bak-$STAMP"
}

delete_number() {
    local NUM OK TMP

    read -rp "Extension to delete (press Enter to cancel): " NUM
    [[ -n $NUM ]] || return 0

    [[ $NUM =~ ^10[0-9]{2}$ ]] && exists "$NUM" || {
        echo "Extension not found"
        return 0
    }

    read -rp "Delete extension $NUM ($(get_name "$NUM"))? [y/N]: " OK
    [[ $OK == [yY] ]] || {
        echo "Cancelled"
        return 0
    }

    backup
    TMP=$(mktemp)

    # Remove [number] and [number-auth] sections, keep comments
    awk -v a="[$NUM]" -v b="[$NUM-auth]" '
        {
            h = $0
            sub(/^[[:space:]]*/, "", h)
            skip = (h ~ /^\[/ && (h == a || h == b))
        }
        !skip || h ~ /^;/
    ' "$PJSIP" > "$TMP"

    cat "$TMP" > "$PJSIP"

    grep -Ev "^[[:space:]]*NAME_$NUM[[:space:]]*=" "$EXT" > "$TMP" || true
    cat "$TMP" > "$EXT"

    rm -f "$TMP"

    reload_asterisk
    echo "Extension $NUM has been removed from the configs. Backups: *.bak-$STAMP"
}

while true; do
    list_numbers

    echo "1) Add extension"
    echo "2) Delete extension"
    echo "3) Rename extension"
    echo "4) Change password"
    echo "0) Exit"

    read -rp "Select an option: " CHOICE || exit 0

    case $CHOICE in
        1) add_number ;;
        2) delete_number ;;
        3) rename_number ;;
        4) change_password ;;
        0) exit 0 ;;
        *) echo "Please enter 1, 2, 3, 4 or 0" ;;
    esac
done