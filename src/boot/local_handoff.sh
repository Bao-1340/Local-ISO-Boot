# BaoNMT local ISO handoff: included in Ventoy Linux initramfs, GPL-3.0-or-later.
# File operations are confined to /ventoy, /dev/baovtoy2 and /dev/ventoy.
# Only create a read-only dm mapping of the validated selected ISO partition.
bao_local_mode() {
    [ "$($BUSYBOX_PATH/hexdump -n 5 -s 455 -e '5/1 "%02x"' "$VTOY_PATH/ventoy_os_param" 2>>"$VTOY_PATH/local-handoff.log")" = "01ca8a5604" ]
}
bao_msg() {
    echo "BaoNMT v5.0.6: $*" >> "$VTOY_PATH/local-handoff.log"
    if [ -c /dev/kmsg ]; then echo "<6>BaoNMT v5.0.6: $*" > /dev/kmsg; fi
    # Console milestones only; avoid spamming the physical machine's boot display.
    case "$*" in
        START*|*READY*|TIMEOUT*|DETAIL*)
            if [ -c /dev/console ]; then echo "BaoNMT v5.0.6: $*" > /dev/console; fi;;
    esac
}
bao_reason() {
    # Keep last reason for the timeout, without logging every retry.
    printf '%s\n' "$*" > "$VTOY_PATH/local-last-reason"
    return 1
}
bao_u64() {
    bao_hex=$("$BUSYBOX_PATH/hexdump" -s "$1" -n 8 -e '8/1 "%02x"' "$VTOY_PATH/ventoy_os_param") || return 1
    [ ${#bao_hex} = 16 ] || return 1
    bao_rev=
    while [ -n "$bao_hex" ]; do
        bao_pair=${bao_hex%"${bao_hex#??}"}
        bao_rev=$bao_pair$bao_rev
        bao_hex=${bao_hex#??}
    done
    echo "$((0x$bao_rev))"
}
bao_check_metadata() {
    # The runtime file may be padded; the defined OS parameter is its first
    # 512 bytes. Read it with the same fixed-width hex format as stock init.
    # Do not depend on stat, hexdump record newline semantics, or awk NR.
    bao_mhex=$("$BUSYBOX_PATH/hexdump" -n 512 -e '512/1 "%02x"' "$VTOY_PATH/ventoy_os_param" 2>>"$VTOY_PATH/local-handoff.log") ||
        { bao_reason "META: hexdump could not read OS parameter"; return 1; }
    [ "${#bao_mhex}" = 1024 ] ||
        { bao_reason "META: expected 1024 hex chars, got ${#bao_mhex}"; return 1; }
    case "$bao_mhex" in *[!0123456789abcdef]*) bao_reason "META: incomplete/nonhex OS parameter"; return 1;; esac
    case "$bao_mhex" in
        20207777772e76656e746f792e6e6574*) ;;
        *) bao_magic=${bao_mhex%"${bao_mhex#????????????????????????????????}"}
           bao_reason "META: unexpected magic $bao_magic"; return 1;;
    esac
    bao_sum=0
    while [ -n "$bao_mhex" ]; do
        bao_pair=${bao_mhex%"${bao_mhex#??}"}
        bao_sum=$(((bao_sum+0x$bao_pair)&255))
        bao_mhex=${bao_mhex#??}
    done
    [ "$bao_sum" = 0 ] ||
        { bao_reason "META: actual byte checksum remainder=$bao_sum"; return 1; }
    if [ ! -f "$VTOY_PATH/local-meta-ok" ]; then
        echo 1 > "$VTOY_PATH/local-meta-ok"
        bao_msg "DETAIL: META verified (512 bytes, magic, checksum)"
    fi
    return 0
}
bao_resolve() {
    # Treat vtoydump as a diagnostic, not the authority for disk selection.
    # Compare the MBR fields, full byte geometry and actual sysfs partition together.
    bao_param="$VTOY_PATH/ventoy_os_param"
    bao_check_metadata || return 1
    bao_sig=$("$BUSYBOX_PATH/hexdump" -s 481 -n 4 -e '4/1 "%02x"' "$bao_param")
    bao_guid=$("$BUSYBOX_PATH/hexdump" -s 17 -n 16 -e '16/1 "%02x"' "$bao_param")
    bao_bytes=$(bao_u64 33) || { bao_reason "cannot decode expected disk size"; return 1; }
    bao_iso_bytes=$(bao_u64 429) || { bao_reason "cannot decode ISO size"; return 1; }
    bao_partno=$("$BUSYBOX_PATH/hexdump" -s 41 -n 2 -e '1/2 "%u"' "$bao_param")
    [ "${#bao_sig}" = 8 ] && [ "${#bao_guid}" = 32 ] && [ "$bao_bytes" -gt 0 ] && [ "$bao_iso_bytes" -gt 0 ] || { bao_reason "invalid source metadata"; return 1; }
    case "$bao_partno" in ""|0|*[!0-9]*) bao_reason "invalid source partition number"; return 1;; esac
    printf 'Expected: MBR=%s ID=%s bytes=%s part=%s ISO=%s\n' "$bao_sig" "$bao_guid" "$bao_bytes" "$bao_partno" "$bao_iso_bytes" > "$VTOY_PATH/local-disk-inventory"
    bao_matches=0
    bao_seen=0
    bao_identity=0
    bao_geometry=0
    for bao_sys in /sys/block/*; do
        bao_name=${bao_sys##*/}
        case "$bao_name" in ""|*[!a-zA-Z0-9_-]*|loop*|ram*|dm-*|sr*|zram*|md*) continue;; esac
        bao_candidate=/dev/$bao_name
        [ -b "$bao_candidate" ] || continue
        bao_seen=$((bao_seen+1))
        bao_csize=$("$BUSYBOX_PATH/cat" "$bao_sys/size" 2>/dev/null)
        bao_css=$("$BUSYBOX_PATH/cat" "$bao_sys/queue/logical_block_size" 2>/dev/null)
        case "$bao_csize" in ""|*[!0-9]*) continue;; esac
        bao_csig=$("$BUSYBOX_PATH/hexdump" -s 440 -n 4 -e '4/1 "%02x"' "$bao_candidate" 2>/dev/null)
        bao_cguid=$("$BUSYBOX_PATH/hexdump" -s 384 -n 16 -e '16/1 "%02x"' "$bao_candidate" 2>/dev/null)
        printf '%s bytes=%s sector=%s MBR=%s ID=%s\n' "$bao_name" "$((bao_csize*512))" "$bao_css" "$bao_csig" "$bao_cguid" >> "$VTOY_PATH/local-disk-inventory"
        [ "$bao_csig" = "$bao_sig" ] && [ "$bao_cguid" = "$bao_guid" ] || continue
        bao_identity=$((bao_identity+1))
        [ "$((bao_csize*512))" = "$bao_bytes" ] || continue
        bao_geometry=$((bao_geometry+1))
        [ "$bao_css" = 512 ] || continue
        [ "$("$BUSYBOX_PATH/hexdump" -s 510 -n 2 -e '2/1 "%02x"' "$bao_candidate" 2>/dev/null)" = 55aa ] || continue
        if [ "$bao_sig" = 00000000 ]; then
            [ "$("$BUSYBOX_PATH/hexdump" -s 512 -n 8 -e '8/1 "%02x"' "$bao_candidate" 2>/dev/null)" = 4546492050415254 ] || continue
        fi
        for bao_ps in "$bao_sys"/*; do
            [ -f "$bao_ps/partition" ] || continue
            [ "$("$BUSYBOX_PATH/cat" "$bao_ps/partition")" = "$bao_partno" ] || continue
            bao_cp=/dev/${bao_ps##*/}
            [ -b "$bao_cp" ] || continue
            bao_cs=$("$BUSYBOX_PATH/cat" "$bao_ps/start")
            bao_cn=$("$BUSYBOX_PATH/cat" "$bao_ps/size")
            case "$bao_cs:$bao_cn" in *[!0-9:]*) continue;; esac
            [ -n "$bao_cs" ] && [ -n "$bao_cn" ] && [ "$bao_cs" -gt 0 ] && [ "$bao_cn" -gt 0 ] && [ "$((bao_cs+bao_cn))" -le "$bao_csize" ] || continue
            bao_matches=$((bao_matches+1))
            bao_disk=$bao_candidate; bao_part=$bao_cp
            bao_start=$bao_cs; bao_count=$bao_cn
            bao_disk_sectors=$bao_csize
        done
    done
    [ "$bao_matches" = 1 ] || { bao_reason "source matches=$bao_matches disks=$bao_seen identity=$bao_identity geometry=$bao_geometry (see inventory)"; return 1; }
    # Both zero is normal for a protective MBR. Do not reject it solely for
    # being zero. Require one exact candidate, GPT, bounded map and ISO media
    # verification (below). If other disks also match, fail closed.
    if [ "$bao_sig:$bao_guid" = "00000000:00000000000000000000000000000000" ]; then
        bao_msg "zero MBR identity: unique GPT candidate $bao_disk; validating image"
    fi
    return 0
}
bao_build_table() {
    # Ventoy 1.1.19 packed image chunks: little endian u32 image start/end
    # (2048 bytes) + u64 disk start/end (512 bytes). Use actual sysfs partition
    # instead of letting vtoydm reselect a disk with a nonunique MBR identity.
    bao_map="$VTOY_PATH/ventoy_image_map"
    bao_map_len=$("$BUSYBOX_PATH/wc" -c < "$bao_map") || return 1
    # wc may emit leading whitespace; shell word splitting removes it.
    set -- $bao_map_len
    [ "$#" = 1 ] || return 1
    bao_map_len=$1
    case "$bao_map_len" in ""|*[!0-9]*) return 1;; esac
    [ "$bao_map_len" -gt 0 ] && [ "$((bao_map_len%24))" = 0 ] && [ "$bao_map_len" -le 16777216 ] || return 1
    "$BUSYBOX_PATH/hexdump" -v -e '24/1 "%02x" "\n"' "$bao_map" |
      "$BUSYBOX_PATH/awk" -v p="$bao_part" -v st="$bao_start" -v n="$bao_count" -v bytes="$bao_iso_bytes" -v chunks="$((bao_map_len/24))" '
        function le(s,o,k,  v,j,a,b,c) {
          v=0
          for(j=k-1;j>=0;j--) {
            a=index("0123456789abcdef",substr(s,o+j*2,1))-1
            b=index("0123456789abcdef",substr(s,o+j*2+1,1))-1
            if(a<0||b<0){bad=1;return -1}
            v=v*256+a*16+b
          }
          if(v>9007199254740991)bad=1
          return v
        }
        BEGIN {want=int((bytes+511)/512); cursor=0; bad=0}
        {
          if(length($0)!=48){bad=1;next}
          a=le($0,1,4); b=le($0,9,4); x=le($0,17,8); y=le($0,33,8)
          len=y-x+1; img=(b-a+1)*4
          if(a*4!=cursor || b<a || y<x || x<st || y>=st+n || cursor>=want){bad=1;next}
          remain=want-cursor
          # Final image extent can be rounded up to a 2048-byte sector.
          if(NR==chunks && remain<=len && len-remain<=3 && img>=remain && img-remain<=3)len=remain
          else if(len!=img || len>remain){bad=1;next}
          printf "%.0f %.0f linear %s %.0f\n",cursor,len,p,x-st
          cursor+=len
        }
        END {if(bad||NR!=chunks||cursor!=want||want<=0)exit 1}
      ' > "$VTOY_PATH/local-dm.table"
}
bao_verify_iso() {
    # For weak protective-MBR identity verify media at the actual mapped
    # physical offsets before dmsetup. Only read bounded sectors of the ISO.
    bao_sector=16
    while [ "$bao_sector" -lt 32 ]; do
        bao_lba=$((bao_sector*4))
        bao_src=$("$BUSYBOX_PATH/awk" -v q="$bao_lba" '$1<=q && q+4<=$1+$2 {printf "%.0f", $5+q-$1; exit}' "$VTOY_PATH/local-dm.table")
        case "$bao_src" in ""|*[!0-9]*) bao_sector=$((bao_sector+1)); continue;; esac
        bao_id=$("$BUSYBOX_PATH/hexdump" -s "$((bao_src*512+1))" -n 5 -e '5/1 "%02x"' "$bao_part" 2>/dev/null)
        case "$bao_id" in 4344303031|4245413031|4e53523032|4e53523033) return 0;; esac
        bao_sector=$((bao_sector+1))
    done
    return 1
}
bao_table_valid() {
    # vtoydm -p emits partition-relative extents; allow whole-disk extents only
    # if all remain inside the exact validated partition. No arbitrary targets.
    "$BUSYBOX_PATH/awk" -v p="$bao_part" -v d="$bao_disk" -v st="$bao_start" -v n="$bao_count" -v bytes="$bao_iso_bytes" '
       BEGIN {end=0; bad=0; target=""}
       NF!=5 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ || $3!="linear" || $5 !~ /^[0-9]+$/ {bad=1;next}
       {if($1!=end || $2<=0)bad=1;
        if(target=="")target=$4; if($4!=target)bad=1;
        if($4==p){if($5+$2>n)bad=1}
        else if($4==d){if($5<st || $5+$2>st+n)bad=1}
        else bad=1;
        end=$1+$2}
       END {want=int((bytes+511)/512);if(bad || end!=want || end==0)exit 1}
    ' "$VTOY_PATH/local-dm.table"
}
bao_aliases() {
    # Never overwrite any pre-existing node (including a real partition).
    for bao_alias in /dev/baovtoy2 /dev/ventoy; do
        [ ! -e "$bao_alias" ] && [ ! -L "$bao_alias" ] || continue
        "$BUSYBOX_PATH/ln" -s /dev/mapper/ventoy "$bao_alias" || return 1
    done
    [ -b /dev/baovtoy2 ] && [ -b /dev/ventoy ] &&
        [ "$($BUSYBOX_PATH/readlink /dev/baovtoy2)" = /dev/mapper/ventoy ] &&
        [ "$($BUSYBOX_PATH/readlink /dev/ventoy)" = /dev/mapper/ventoy ]
}
bao_prepare() {
    bao_local_mode || return 1
    # Some initramfs have no /dev, /sys, or /proc until their real init mounts
    # devtmpfs/sysfs/proc. Do not redirect to /dev/null early or create a fake node.
    if [ ! -c /dev/null ] || [ ! -d /sys/block ] || [ ! -r /proc/devices ]; then
        bao_reason "waiting for devtmpfs/sysfs/proc"; return 1
    fi
    if [ -f "$VTOY_PATH/local-map-ready" ] && [ -b /dev/mapper/ventoy ]; then
        bao_aliases; return $?
    fi
    # Multiple udev/inotify invocations may race the background worker.
    "$BUSYBOX_PATH/mkdir" "$VTOY_PATH/local-map-lock" 2>/dev/null || return 1
    (
        trap '"$BUSYBOX_PATH/rmdir" "$VTOY_PATH/local-map-lock" 2>/dev/null' EXIT
        bao_resolve || exit 1
        if [ ! -f "$VTOY_PATH/local-source-ok" ]; then
            echo 1 > "$VTOY_PATH/local-source-ok"
            bao_msg "DETAIL: SOURCE $bao_disk partition=$bao_part iso_bytes=$bao_iso_bytes"
        fi
        [ ! -e /dev/mapper/ventoy ] && [ ! -L /dev/mapper/ventoy ] || { bao_reason "mapper node already exists"; exit 1; }
        # Keep the already-tested upstream path for a nonzero identity;
        # independently validate its output. Zero identity uses our explicit
        # partition-relative conversion, with no upstream disk reselection.
        if [ "$bao_sig:$bao_guid" = "00000000:00000000000000000000000000000000" ] ||
           ! "$VTOY_PATH/tool/vtoydm" -p -f "$VTOY_PATH/ventoy_image_map" -d "$bao_disk" > "$VTOY_PATH/local-dm.table" 2>>"$VTOY_PATH/local-handoff.log" ||
           ! bao_table_valid; then
            bao_build_table || { bao_reason "invalid binary extent map or unsupported extent geometry"; exit 1; }
        fi
        bao_table_valid || { bao_reason "REJECTED invalid dm table"; exit 1; }
        if [ "$bao_sig:$bao_guid" = "00000000:00000000000000000000000000000000" ]; then
            bao_verify_iso || { bao_reason "zero identity: mapped ISO descriptor not found"; exit 1; }
            bao_msg "unique GPT source and ISO descriptor verified"
        fi
        if [ ! -f "$VTOY_PATH/local-table-ok" ]; then
            echo 1 > "$VTOY_PATH/local-table-ok"
            bao_msg "DETAIL: TABLE verified, creating read-only mapper"
        fi
        # Module loading is confined to the live initramfs.
        if ! "$BUSYBOX_PATH/grep" -q device-mapper /proc/devices; then
            for bao_modprobe in /sbin/modprobe /usr/sbin/modprobe "$BUSYBOX_PATH/modprobe"; do
                [ -x "$bao_modprobe" ] || continue
                "$bao_modprobe" dm_mod >>"$VTOY_PATH/local-handoff.log" 2>&1 && break
            done
        fi
        "$BUSYBOX_PATH/grep" -q device-mapper /proc/devices || { bao_reason "device-mapper unavailable"; exit 1; }
        bao_dm=
        for bao_bin in /sbin/dmsetup /usr/sbin/dmsetup "$VTOY_PATH/tool/dmsetup"; do
            [ -x "$bao_bin" ] && "$bao_bin" version >/dev/null 2>&1 || continue
            bao_dm=$bao_bin; break
        done
        [ -n "$bao_dm" ] || { bao_reason "dmsetup not usable"; exit 1; }
        "$bao_dm" info ventoy >/dev/null 2>&1 && { bao_reason "mapper already registered"; exit 1; }
        "$bao_dm" --readonly create ventoy "$VTOY_PATH/local-dm.table" >>"$VTOY_PATH/local-handoff.log" 2>&1 || { bao_reason "dmsetup readonly create failed"; exit 1; }
        # Some initramfs have no udev mapper symlinks: create only mapper-owned nodes.
        "$bao_dm" mknodes ventoy >>"$VTOY_PATH/local-handoff.log" 2>&1
        [ -b /dev/mapper/ventoy ] || { bao_reason "mapper created but node missing"; exit 1; }
        echo 1 > "$VTOY_PATH/local-map-ready"
        bao_aliases || { bao_reason "synthetic alias unavailable"; exit 1; }
        bao_msg "read-only ISO mapper READY"
        exit 0
    )
}
bao_wait() {
    bao_local_mode || return 1
    bao_n=0
    # Multiple stock hooks may invoke this; report one initial milestone.
    if [ ! -e "$VTOY_PATH/local-started" ]; then
        echo 1 > "$VTOY_PATH/local-started"
        bao_msg "START: waiting for physical ISO source"
    fi
    while [ "$bao_n" -lt 120 ]; do
        bao_prepare && return 0
        bao_n=$((bao_n+1))
        "$BUSYBOX_PATH/sleep" 0.25
    done
    bao_last=$("$BUSYBOX_PATH/cat" "$VTOY_PATH/local-last-reason" 2>>"$VTOY_PATH/local-handoff.log")
    bao_msg "TIMEOUT: ${bao_last:-worker did not reach source resolution}"
    if [ -f "$VTOY_PATH/local-disk-inventory" ]; then
        while IFS= read -r bao_line; do bao_msg "DETAIL: $bao_line"; done < "$VTOY_PATH/local-disk-inventory"
    fi
    if [ -c /dev/console ]; then
        "$BUSYBOX_PATH/cat" /proc/partitions > /dev/console 2>/dev/null
    fi
    return 1
}

