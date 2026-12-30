#!/usr/bin/env bash
# Source-only APT module installation and repair; caller supplies privileges.
_acfs_apt_system_binary() {
    local name="${1:-}" candidate="" version=""
    [[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || return 2
    if [[ "$name" == timeout ]]; then
        for candidate in /usr/bin/gnutimeout /usr/bin/timeout /bin/timeout; do
            [[ -f "$candidate" && -x "$candidate" ]] || continue
            version="$("$candidate" --version 2>/dev/null)" || continue
            if [[ "$version" == 'timeout (GNU coreutils) '* ]]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done
        return 1
    fi
    for candidate in "/usr/bin/$name" "/bin/$name" "/usr/sbin/$name" "/sbin/$name"; do
        if [[ -f "$candidate" && -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}
_acfs_apt_command() {
    local binary=""
    binary="$(_acfs_apt_system_binary "$1")" || return 127
    shift
    "$binary" "$@"
}
_acfs_apt_probe_command() {
    local binary="" timeout_bin=""
    timeout_bin="$(_acfs_apt_system_binary timeout)" || return 2
    if [[ "$1" == /* ]]; then
        binary="$1"
        [[ -f "$binary" && -x "$binary" ]] || return 1
    else
        binary="$(_acfs_apt_system_binary "$1")" || return 1
    fi
    shift
    "$timeout_bin" --kill-after=5s 15s "$binary" "$@"
}
# 0 healthy, 1 missing/unhealthy, 2 unsupported; preserve external failure codes.
acfs_apt_module_probe() (
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
    unset APT_CONFIG BASH_ENV ENV
    local module="${1:-}" package="" status="" version="" code=0
    [[ $# -eq 1 ]] || return 2
    case "$module" in
        network.tailscale)
            _acfs_apt_probe_command tailscale version || return $?
            status="$(_acfs_apt_probe_command systemctl is-enabled tailscaled)" || code=$?
            if (( code == 0 )); then
                [[ -n "$status" ]] || return 2
                printf '%s\n' "$status"
                return 0
            fi
            # Probe errors are not permission to reinstall or enable a service.
            # Preserve explicitly masked services too.
            case "$code:$status" in
                1:disabled|1:not-found|4:not-found) return 1 ;;
                1:*|4:*) return 2 ;;
                *) return "$code" ;;
            esac
            ;;
        tools.vault) _acfs_apt_probe_command vault --version ;;
        cli.modern.minisign) _acfs_apt_probe_command minisign -v ;;
        db.postgres18)
            for package in postgresql-18 postgresql-client-18; do
                status="$(_acfs_apt_probe_command dpkg-query -W '-f=${db:Status-Status}' "$package")" || return $?
                [[ "$status" == installed ]] || return 1
            done
            version="$(_acfs_apt_probe_command /usr/lib/postgresql/18/bin/postgres --version)" || return $?
            [[ "$version" == 'postgres (PostgreSQL) 18.'* ]] || return 1
            version="$(_acfs_apt_probe_command /usr/lib/postgresql/18/bin/psql --version)" || return $?
            [[ "$version" == 'psql (PostgreSQL) 18.'* ]]
            ;;
        *) printf 'Unsupported APT module: %s\n' "$module" >&2; return 2 ;;
    esac
)
# Keep custom repository configuration intact.
_acfs_apt_check_repository() {
    local key="$1" source="$2" expected="$3" path="" links="" actual=""
    for path in /etc/apt "${key%/*}" "${source%/*}" "$key" "$source"; do
        if [[ -L "$path" ]]; then
            printf 'Refusing symlinked package repository path: %s\n' "$path" >&2
            return 1
        fi
    done
    for path in "$key" "$source"; do
        if [[ -e "$path" ]]; then
            [[ -f "$path" ]] || { printf 'Refusing non-regular repository file: %s\n' "$path" >&2; return 1; }
            links="$(_acfs_apt_command stat -c %h "$path")" || return $?
            [[ "$links" == 1 ]] || { printf 'Refusing linked repository file: %s\n' "$path" >&2; return 1; }
        fi
    done
    if [[ -e "$source" ]]; then
        actual="$(_acfs_apt_command cat "$source")" || return $?
        if [[ "$actual" != "$expected" ]]; then
            printf 'Existing %s differs from this release\047s repository; review it before retrying.\n' "$source" >&2
            return 1
        fi
    fi
}
# A new server has no /root/.gnupg, and without these options gpg stops there
# instead of reading the key.
_acfs_apt_check_key() {
    _acfs_apt_probe_command gpg --batch --no-options --no-keyring --trust-model always --show-keys "$1" >/dev/null
}
# Stage complete metadata; retain failed staging for diagnosis.
_acfs_apt_prepare_repository() {
    local key="$1" source="$2" expected="$3" key_url="$4" format="$5" mode="${6:-install}"
    local temporary="" retained="" need_key=false key_status=0
    _acfs_apt_check_repository "$key" "$source" "$expected" || return $?
    _acfs_apt_command install -d -m 0755 "${key%/*}" "${source%/*}" || return $?
    if [[ ! -s "$key" ]]; then
        need_key=true
    elif [[ "$mode" == repair ]]; then
        _acfs_apt_check_key "$key" 2>/dev/null || key_status=$?
        case "$key_status" in
            0) ;;
            2) need_key=true ;;
            *) return "$key_status" ;;
        esac
    fi
    if [[ "$need_key" == true ]]; then
        temporary="$(_acfs_apt_command mktemp "${key%/*}/.acfs-key.XXXXXX")" || return $?
        if [[ "$format" == armored ]]; then
            _acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 "$key_url" \
                | _acfs_apt_command gpg --batch --dearmor > "$temporary" || return $?
        else
            _acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 "$key_url" > "$temporary" || return $?
        fi
        [[ -s "$temporary" ]] || { printf 'Repository key download was empty.\n' >&2; return 1; }
        _acfs_apt_check_key "$temporary" || return $?
        _acfs_apt_command chmod 0644 "$temporary" || return $?
        # Repair a truncated managed key only after validating its replacement.
        # Retain the previous bytes; valid existing keys are never replaced.
        if [[ -e "$key" && "$mode" == repair ]]; then
            retained="$(_acfs_apt_command mktemp -d "${key%/*}/.acfs-key-retained.XXXXXX")" || return $?
            _acfs_apt_command mv -nT "$key" "$retained/original.gpg" || return $?
            [[ ! -e "$key" && ! -L "$key" ]] || return 1
            printf 'Previous incomplete repository key retained at %s\n' "$retained/original.gpg" >&2
        fi
        _acfs_apt_command mv -T "$temporary" "$key" || return $?
    fi
    if [[ ! -e "$source" ]]; then
        temporary="$(_acfs_apt_command mktemp "${source%/*}/.acfs-source.XXXXXX")" || return $?
        printf '%s\n' "$expected" > "$temporary" || return $?
        _acfs_apt_command chmod 0644 "$temporary" || return $?
        _acfs_apt_command mv -T "$temporary" "$source" || return $?
    fi
}
# Ubuntu 22.04 has no minisign package. 24.04's needs only libraries 22.04 has,
# and Ubuntu signs both archives with the same key. Its package list goes to a
# temporary folder, so everything else keeps coming from 22.04.
_acfs_apt_install_noble_minisign() (
    local ID="" VERSION_ID="" architecture="" mirror="" work="" package=""
    local key=/usr/share/keyrings/ubuntu-archive-keyring.gpg
    local -a noble=()
    # shellcheck source=/dev/null
    . /etc/os-release || return $?
    if [[ "$ID:$VERSION_ID" != ubuntu:22.04 ]]; then
        printf 'The package lists of this system have no minisign package.\n' >&2
        return 1
    fi
    architecture="$(_acfs_apt_command dpkg --print-architecture)" || return $?
    case "$architecture" in
        amd64) mirror=http://archive.ubuntu.com/ubuntu ;;
        arm64) mirror=http://ports.ubuntu.com/ubuntu-ports ;;
        *) printf 'No minisign package for %s.\n' "$architecture" >&2; return 1 ;;
    esac
    umask 022
    work="$(_acfs_apt_command mktemp -d)" || return $?
    trap '_acfs_apt_command rm -rf -- "$work"' EXIT
    # apt downloads as its own user, who must be able to reach the folder.
    _acfs_apt_command chmod 0755 "$work" || return $?
    _acfs_apt_command mkdir -p "$work/lists/partial" "$work/cache/archives/partial" || return $?
    printf 'deb [signed-by=%s] %s noble universe\n' "$key" "$mirror" > "$work/sources.list" || return $?
    noble=(-o "Dir::Etc::SourceList=$work/sources.list" -o Dir::Etc::SourceParts=-
        -o "Dir::State::Lists=$work/lists" -o "Dir::Cache=$work/cache" -o Acquire::Languages=none
        -o Acquire::Retries=3)
    _acfs_apt_command apt-get "${noble[@]}" -o APT::Update::Error-Mode=any update || return $?
    cd -- "$work" || return $?
    _acfs_apt_command apt-get "${noble[@]}" download minisign || return $?
    for package in "$work"/minisign_*.deb; do
        [[ -f "$package" ]] || break
        _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y "$package"
        return
    done
    printf 'Ubuntu 24.04 minisign package was not downloaded.\n' >&2
    return 1
)
acfs_apt_module_install() (
    # if/! callers suppress errexit: explicitly check every step.
    set -o pipefail
    umask 077
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
    unset APT_CONFIG BASH_ENV ENV
    local module="${1:-}" mode="${2:-install}" codename="" architecture="" inventory=""
    local source="" key="" url="" use_pgdg=false package=""
    local -a reinstall=() no_remove=() packages=()
    [[ $# -ge 1 && $# -le 2 ]] || return 2
    case "$mode" in
        install) ;;
        repair) reinstall=(--reinstall); no_remove=(--no-remove) ;;
        *) printf 'Unknown APT module operation: %s\n' "$mode" >&2; return 2 ;;
    esac
    case "$module" in network.tailscale|tools.vault|db.postgres18|cli.modern.minisign|utils.mdwb) ;; *) return 2 ;; esac
    if [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == arch ]] || ! _acfs_apt_system_binary apt-get >/dev/null; then
        printf 'This module requires the Ubuntu/Debian APT installation path: %s\n' "$module" >&2
        return 2
    fi
    case "$module" in
        network.tailscale)
            codename="$(_acfs_apt_command lsb_release -cs 2>/dev/null)" || codename=jammy
            case "$codename" in oracular|plucky|questing) codename=noble ;; esac
            [[ "$codename" =~ ^[a-z][a-z0-9-]*$ ]] || return 2
            key=/usr/share/keyrings/tailscale-archive-keyring.gpg
            source=/etc/apt/sources.list.d/tailscale.list
            url="https://pkgs.tailscale.com/stable/ubuntu/${codename}.noarmor.gpg"
            _acfs_apt_prepare_repository "$key" "$source" \
                "deb [signed-by=$key] https://pkgs.tailscale.com/stable/ubuntu $codename main" "$url" binary "$mode" || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" tailscale || return $?
            _acfs_apt_command systemctl enable tailscaled
            ;;
        tools.vault)
            codename="$(_acfs_apt_command lsb_release -cs 2>/dev/null)" || codename=noble
            architecture="$(_acfs_apt_command dpkg --print-architecture 2>/dev/null)" || architecture=amd64
            [[ "$codename" =~ ^[a-z][a-z0-9-]*$ && "$architecture" =~ ^[a-z0-9][a-z0-9-]*$ ]] || return 2
            inventory="$(_acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 \
                "https://apt.releases.hashicorp.com/dists/${codename}/main/binary-${architecture}/Packages" 2>/dev/null)" || inventory=""
            if [[ $'\n'"$inventory"$'\n' != *$'\nPackage: vault\n'* ]]; then
                codename=noble
            fi
            key=/usr/share/keyrings/hashicorp-archive-keyring.gpg
            source=/etc/apt/sources.list.d/hashicorp.list
            _acfs_apt_prepare_repository "$key" "$source" \
                "deb [signed-by=$key] https://apt.releases.hashicorp.com $codename main" \
                https://apt.releases.hashicorp.com/gpg armored "$mode" || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" vault
            ;;
        cli.modern.minisign)
            if _acfs_apt_command apt-cache show minisign >/dev/null 2>&1; then
                _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" minisign
            else
                _acfs_apt_install_noble_minisign
            fi
            ;;
        utils.mdwb)
            # What mdwb's installer checks for, then all that Playwright lists for
            # Chromium: with one missing, both would call sudo. Ubuntu 24.04
            # added "t64" to some of the names.
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            inventory="$(_acfs_apt_command apt-cache pkgnames lib)" || return $?
            for package in git libatomic1 tesseract-ocr xvfb \
                fonts-freefont-ttf fonts-ipafont-gothic fonts-liberation fonts-noto-color-emoji \
                fonts-tlwg-loma-otf fonts-unifont fonts-wqy-zenhei xfonts-cyrillic xfonts-scalable \
                libasound2 libatk-bridge2.0-0 libatk1.0-0 libatspi2.0-0 libcairo2 libcups2 libdbus-1-3 \
                libdrm2 libfontconfig1 libfreetype6 libgbm1 libglib2.0-0 libnspr4 libnss3 libpango-1.0-0 \
                libwayland-client0 libx11-6 libxcb1 libxcomposite1 libxdamage1 libxext6 libxfixes3 \
                libxkbcommon0 libxrandr2; do
                [[ $'\n'"$inventory"$'\n' != *$'\n'"${package}t64"$'\n'* ]] || package+=t64
                packages+=("$package")
            done
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y --no-install-recommends \
                "${reinstall[@]}" "${packages[@]}"
            ;;
        db.postgres18)
            local ID="" VERSION_ID="" VERSION_CODENAME=""
            # shellcheck source=/dev/null
            . /etc/os-release || return $?
            case "$ID:$VERSION_ID:$VERSION_CODENAME" in
                ubuntu:26.04:resolute) ;;
                ubuntu:24.04:noble|ubuntu:22.04:jammy) use_pgdg=true ;;
                *) printf '%s\n' 'PostgreSQL 18 requires Ubuntu 22.04, 24.04 or 26.04 LTS; complete the OS upgrade first.' >&2; return 2 ;;
            esac
            if [[ "$use_pgdg" == true ]]; then
                key=/etc/apt/keyrings/postgresql.gpg
                source=/etc/apt/sources.list.d/pgdg.list
                _acfs_apt_prepare_repository "$key" "$source" \
                    "deb [signed-by=$key] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
                    https://www.postgresql.org/media/keys/ACCC4CF8.asc armored "$mode" || return $?
            fi
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y \
                "${reinstall[@]}" postgresql-18 postgresql-client-18
            ;;
    esac
)
