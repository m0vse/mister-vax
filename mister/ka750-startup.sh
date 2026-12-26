# VAX750 LAN: BEGIN
autonet=/media/fat/Scripts/ka750-autonet.py
if [ -f "$autonet" ]; then
    case "$1" in
        stop|restart) python3 -I "$autonet" stop ;;
    esac
    case "$1" in
        start|restart) nohup python3 -I "$autonet" start </dev/null >/tmp/ka750-autonet.log 2>&1 & ;;
    esac
fi
# VAX750 LAN: END
