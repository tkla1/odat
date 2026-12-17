#!/usr/bin/env bash
#
# Developer regression-test script.
#
# Purpose: run every ODAT module against a known, disposable test database to
# check that the code still works after a modification (refactor, bug fix, new
# feature). It is a smoke test for ODAT itself, and it is what CI runs against
# Oracle Database Free.
#
# It is NOT an auditing tool: do not use it to assess or pentest a real/target
# database. Point it at your own lab instance only.
#
# Configuration (environment variables, all optional):
#   ODAT_TEST_HOST       database host                       (default 192.168.56.102)
#   ODAT_TEST_PORT       listener port                       (default 1521)
#   ODAT_TEST_SID        SID                                 (default ORCL)
#   ODAT_TEST_SERVICE    service name. When set, it is used with -n instead of the SID
#   ODAT_TEST_USER       account used by the authenticated tests (default SYS)
#   ODAT_TEST_PASSWORD   its password                        (default oracle)
#   ODAT_TEST_SYSDBA     1 to add --sysdba to authenticated tests (default 0)
#   ODAT_TEST_PROFILE    name of a file in tests/profiles/ that lists the tests to
#                        skip and the tests known to be unsupported on that kind of
#                        database, e.g. oracle-free (default: none)
#   ODAT_TEST_FILTER     only run tests whose command matches this extended regex
#   ODAT_TEST_WAIT       seconds to wait for the listener before giving up (default 0)
#   ODAT_TEST_TIMEOUT    per-test timeout in seconds, if `timeout` is installed (default 900)
#   ODAT_TEST_LOG_DIR    where per-test logs go               (default ./odat-test-logs)
#   ODAT_TEST_REPORT     write a Markdown summary to this file (default: none)
#   ODAT_TEST_ASSUME_YES 1 to skip the confirmation prompt (also skipped when CI=true)
#   ODAT_BIN             how to start ODAT                    (default ./odat.py)
#   ODAT_TEST_VERBOSE    verbosity flags given to every test   (default -vv)
#
# Result of each test:
#   PASS         exit code 0 and no Python traceback in the output
#   FAIL         non-zero exit code or a Python traceback: a regression
#   UNSUPPORTED  failed, but the profile marks it as unsupported on this database
#   XPASS        passed although the profile marks it as unsupported (informational)
#   SKIP         not run (profile "skip" entry or ODAT_TEST_FILTER)
#
# Exit code: 0 when there is no FAIL, 1 when at least one test FAILs,
# 2 when the database cannot be reached or the credentials are refused.

set -u

HOST="${ODAT_TEST_HOST:-192.168.56.102}"
PORT="${ODAT_TEST_PORT:-1521}"
SERVICE="${ODAT_TEST_SERVICE:-}"
SID="${ODAT_TEST_SID:-ORCL}"
USER_NAME="${ODAT_TEST_USER:-SYS}"
PASSWORD="${ODAT_TEST_PASSWORD:-oracle}"
PROFILE="${ODAT_TEST_PROFILE:-}"
FILTER="${ODAT_TEST_FILTER:-}"
WAIT_SECONDS="${ODAT_TEST_WAIT:-0}"
TEST_TIMEOUT="${ODAT_TEST_TIMEOUT:-900}"
LOG_DIR="${ODAT_TEST_LOG_DIR:-./odat-test-logs}"
REPORT="${ODAT_TEST_REPORT:-}"
ODATBIN="${ODAT_BIN:-./odat.py}"
VERBOSE="${ODAT_TEST_VERBOSE--vv}"

SRV="-s $HOST -p $PORT"
if [ -n "$SERVICE" ]; then
	TARGET="-n $SERVICE"
	SID="$SERVICE"
else
	TARGET="-d $SID"
fi
CREDS="-U $USER_NAME -P $PASSWORD"
if [ "${ODAT_TEST_SYSDBA:-0}" = "1" ]; then
	CREDS="$CREDS --sysdba"
fi

EXIT_UNREACHABLE=2
TRACEBACK_RE='Traceback \(most recent call last\)'

if [ -t 1 ]; then
	C_OK='\e[0;32m'; C_KO='\e[0;31m'; C_WARN='\e[0;33m'; C_TITLE='\e[1m\e[96m'; C_END='\e[m'
else
	C_OK=''; C_KO=''; C_WARN=''; C_TITLE=''; C_END=''
fi

tests=( "$ODATBIN all $SRV"
	"$ODATBIN all $SRV --accounts-file=./accounts/accounts_small.txt --sid-charset '01' --sids-max-size=2"
	"$ODATBIN all $SRV --no-alias-like-sid --sids-file=./resources/sids.txt"
	"$ODATBIN all $SRV $TARGET" 
	"$ODATBIN all $SRV $TARGET $CREDS"
	"$ODATBIN all $SRV $TARGET $CREDS"
	"$ODATBIN sidguesser $SRV --sids-max-size=1 --sid-charset='1234'"
	"$ODATBIN sidguesser $SRV --sids-file=./resources/sids.txt"
	"$ODATBIN snguesser $SRV --service-name-max-size=1 --service-name-charset='1234'"
	"$ODATBIN snguesser $SRV --service-name-file=./resources/sids.txt"
	"$ODATBIN passwordguesser $SRV $TARGET"
	"$ODATBIN passwordguesser $SRV $TARGET --accounts-file=./accounts/accounts_small.txt"
	"$ODATBIN utlhttp $SRV $TARGET $CREDS --test-module"
	"$ODATBIN utlhttp $SRV $TARGET $CREDS --scan-ports 127.0.0.1 1521,443,22"
	"$ODATBIN utlhttp $SRV $TARGET $CREDS --scan-ports 127.0.0.1 20-30"
	"echo 'GET / HTTP/1.0\n\n' > ./temp.txt; $ODATBIN utlhttp $SRV $TARGET $CREDS --send google.com 80 temp.txt ;rm ./temp.txt"
	"$ODATBIN httpuritype $SRV $TARGET $CREDS --test-module"
	"$ODATBIN httpuritype $SRV $TARGET $CREDS --scan-ports 127.0.0.1 1521,443,22"
	"$ODATBIN httpuritype $SRV $TARGET $CREDS --scan-ports 127.0.0.1 20-30"
	"$ODATBIN httpuritype $SRV $TARGET $CREDS --url 127.0.0.1:80"
	"$ODATBIN utltcp $SRV $TARGET $CREDS --test-module"
	"$ODATBIN utltcp $SRV $TARGET $CREDS --scan-ports 127.0.0.1 1521,443,22"
	"$ODATBIN utltcp $SRV $TARGET $CREDS --scan-ports 127.0.0.1 20-30"
	"echo 'GET / HTTP/1.0\n\n' > ./temp.txt; $ODATBIN utltcp $SRV $TARGET $CREDS --send-packet 127.0.0.1 80 ./temp.txt ;rm ./temp.txt"
	"$ODATBIN ctxsys $SRV $TARGET $CREDS --test-module"
	"$ODATBIN ctxsys $SRV $TARGET $CREDS --getFile /etc/passwd"
	"$ODATBIN externaltable $SRV $TARGET $CREDS --test-module"
	"$ODATBIN externaltable $SRV $TARGET $CREDS --getFile  /tmp/ temp.sh passwd.txt"
	"$ODATBIN externaltable $SRV $TARGET $CREDS --exec /tmp/ temp.sh"
	"$ODATBIN dbmsxslprocessor $SRV $TARGET $CREDS --test-module"
	"$ODATBIN dbmsxslprocessor $SRV $TARGET $CREDS --putFile /tmp/ file.txt ./accounts/accounts_small.txt"
	"$ODATBIN dbmsadvisor $SRV $TARGET $CREDS --test-module"
	"$ODATBIN dbmsadvisor $SRV $TARGET $CREDS --putFile /tmp/ file.txt ./accounts/accounts_small.txt"
	"$ODATBIN utlfile $SRV $TARGET $CREDS --test-module --getFile /etc/ passwd passwd.txt"
	"$ODATBIN utlfile $SRV $TARGET $CREDS --putFile /tmp/ file.txt ./accounts/accounts_small.txt"
	"$ODATBIN utlfile $SRV $TARGET $CREDS --removeFile /tmp/ file.txt"
	"$ODATBIN dbmsscheduler $SRV $TARGET $CREDS --test-module"
	"$ODATBIN dbmsscheduler $SRV $TARGET $CREDS --exec /bin/ls"
	"$ODATBIN dbmsscheduler $SRV $TARGET $CREDS --put-file ./accounts/accounts_small.txt /tmp/odat_sched.txt --sched-credential ODAT_CRED"
	"$ODATBIN dbmsscheduler $SRV $TARGET $CREDS --get-file /tmp/odat_sched.txt ./odat_sched_dl.txt --sched-credential ODAT_CRED; rm -f ./odat_sched_dl.txt"
	"$ODATBIN java $SRV $TARGET $CREDS --test-module"
	"$ODATBIN java $SRV $TARGET $CREDS --exec /bin/ls"
	"$ODATBIN java $SRV $TARGET $CREDS --info"
	"$ODATBIN java $SRV $TARGET $CREDS --drives"
	"$ODATBIN java $SRV $TARGET $CREDS --ls /tmp/"
	"$ODATBIN java $SRV $TARGET $CREDS --mkdir /tmp/odat_test_dir"
	"$ODATBIN java $SRV $TARGET $CREDS --stat /tmp/odat_test_dir"
	"$ODATBIN java $SRV $TARGET $CREDS --upload ./accounts/accounts_small.txt /tmp/odat_test.txt"
	"$ODATBIN java $SRV $TARGET $CREDS --cat /tmp/odat_test.txt"
	"$ODATBIN java $SRV $TARGET $CREDS --download /tmp/odat_test.txt ./odat_dl.txt; rm -f ./odat_dl.txt"
	"$ODATBIN java $SRV $TARGET $CREDS --find /tmp/ odat_test"
	"$ODATBIN java $SRV $TARGET $CREDS --grep /tmp/ oracle"
	"$ODATBIN java $SRV $TARGET $CREDS --rm /tmp/odat_test.txt"
	"$ODATBIN java $SRV $TARGET $CREDS --rm /tmp/odat_test_dir"
	"$ODATBIN passwordstealer $SRV $TARGET $CREDS --test-module"
	"$ODATBIN passwordstealer $SRV $TARGET $CREDS --get-passwords-from-history"
	"$ODATBIN passwordstealer $SRV $TARGET $CREDS --get-passwords"
	"$ODATBIN passwordstealer $SRV $TARGET $CREDS --get-passwords-ddl"
	"$ODATBIN oradbg $SRV $TARGET $CREDS --test-module"
	"$ODATBIN oradbg $SRV $TARGET $CREDS --exec /bin/ls"
	"sudo $ODATBIN stealremotepwds $SRV $TARGET --test-module"
	"sudo $ODATBIN stealremotepwds $SRV $TARGET --user-list ./accounts/accounts_small.txt --get-all-passwords"
	"sudo chmod o+r sessions-$HOST-$PORT-$SID.odat.challenge; $ODATBIN stealremotepwds $SRV $TARGET --decrypt-sessions sessions-$HOST-$PORT-$SID.odat.challenge ./accounts/accounts_small.txt"
	"$ODATBIN dbmslob $SRV $TARGET $CREDS --test-module"
	"$ODATBIN dbmslob $SRV $TARGET $CREDS --getFile /etc/ passwd temp.txt"
	"$ODATBIN smb $SRV $TARGET $CREDS --test-module"
	"$ODATBIN smb $SRV $TARGET $CREDS --capture 127.0.0.1 SHARE"
	"$ODATBIN search $SRV $TARGET $CREDS --column-names '%password%'"
	"$ODATBIN search $SRV $TARGET $CREDS --column-names '%password%' --show-empty-columns"
	"$ODATBIN search $SRV $TARGET $CREDS --pwd-column-names --show-empty-columns"
	"$ODATBIN search $SRV $TARGET $CREDS --pwd-column-names"
	"$ODATBIN search $SRV $TARGET $CREDS --basic-info"
	"$ODATBIN search $SRV $TARGET $CREDS --desc-tables"
	"$ODATBIN search $SRV $TARGET $CREDS --dump 'DUAL'"
	"$ODATBIN search $SRV $TARGET $CREDS --dump '%DUAL%' --max-rows 5"
	"$ODATBIN search $SRV $TARGET $CREDS --dump '%DUAL%' --no-views --max-rows 5"
	"$ODATBIN search $SRV $TARGET $CREDS --dump-all --dump-file ./odat_dumpall.xlsx --max-rows 5; rm -f ./odat_dumpall.xlsx"
	"$ODATBIN privesc $SRV $TARGET $CREDS --test-module"
	"$ODATBIN privesc $SRV $TARGET $CREDS --get-privs"
	"$ODATBIN privesc $SRV $TARGET $CREDS --get-detailed-privs"
	"$ODATBIN cve $SRV $TARGET $CREDS --test-module"
	"$ODATBIN tnscmd $SRV --ping"
	"$ODATBIN tnscmd $SRV --version"
	"$ODATBIN tnscmd $SRV --status"
	"$ODATBIN tnspoison $SRV $TARGET --test-module"
	"$ODATBIN userlikepwd $SRV $TARGET $CREDS --run"
	"$ODATBIN unwrapper $SRV $TARGET $CREDS --test-module"
      )

# ---------------------------------------------------------------------------
# Profile: "kind | extended regex matched against the command | reason"
# kind is "skip" (never run) or "unsupported" (run, a failure is expected).
# ---------------------------------------------------------------------------
PROFILE_KINDS=(); PROFILE_PATTERNS=(); PROFILE_REASONS=()
if [ -n "$PROFILE" ]; then
	PROFILE_FILE="$PROFILE"
	[ -f "$PROFILE_FILE" ] || PROFILE_FILE="$(dirname "$0")/tests/profiles/$PROFILE"
	if [ ! -f "$PROFILE_FILE" ]; then
		echo "Profile '$PROFILE' not found (looked for $PROFILE and $PROFILE_FILE)" >&2
		exit $EXIT_UNREACHABLE
	fi
	while IFS='|' read -r kind pattern reason; do
		kind="$(echo "$kind" | xargs)"
		case "$kind" in ''|\#*) continue ;; esac
		pattern="$(echo "$pattern" | sed -e 's/^ *//' -e 's/ *$//')"
		PROFILE_KINDS+=("$kind"); PROFILE_PATTERNS+=("$pattern"); PROFILE_REASONS+=("$(echo "$reason" | xargs)")
	done < "$PROFILE_FILE"
fi

# Sets MATCH_KIND and MATCH_REASON for a command (empty when no entry matches)
function profileLookup {
	MATCH_KIND=""; MATCH_REASON=""
	local i
	for i in "${!PROFILE_PATTERNS[@]}"; do
		if echo "$1" | grep -Eq -- "${PROFILE_PATTERNS[$i]}"; then
			MATCH_KIND="${PROFILE_KINDS[$i]}"; MATCH_REASON="${PROFILE_REASONS[$i]}"
			return
		fi
	done
}

function waitForListener {
	local deadline=$(( $(date +%s) + WAIT_SECONDS ))
	while true; do
		if (exec 3<>"/dev/tcp/$HOST/$PORT") 2>/dev/null; then
			return 0
		fi
		[ "$(date +%s)" -ge "$deadline" ] && return 1
		sleep 5
	done
}

function preflight {
	echo -e "${C_TITLE}[+] Pre-flight: listener on $HOST:$PORT${C_END}"
	if ! waitForListener; then
		echo -e "${C_KO}Cannot reach $HOST:$PORT (waited ${WAIT_SECONDS}s). Nothing was tested.${C_END}" >&2
		exit $EXIT_UNREACHABLE
	fi
	echo -e "${C_TITLE}[+] Pre-flight: authenticated connection ($TARGET as $USER_NAME)${C_END}"
	# The listener often opens before the database is open, so retry until the deadline
	local log="$LOG_DIR/000-preflight.log"
	local deadline=$(( $(date +%s) + WAIT_SECONDS ))
	while true; do
		if $ODATBIN search $SRV $TARGET $CREDS --basic-info > "$log" 2>&1 && ! grep -Eq "$TRACEBACK_RE" "$log"; then
			return 0
		fi
		[ "$(date +%s)" -ge "$deadline" ] && break
		sleep 10
	done
	tail -n 30 "$log" >&2
	echo -e "${C_KO}Cannot connect to the database with the given credentials. Nothing was tested.${C_END}" >&2
	exit $EXIT_UNREACHABLE
}

TIMEOUT_CMD=""
if command -v timeout >/dev/null 2>&1; then TIMEOUT_CMD="timeout $TEST_TIMEOUT"
elif command -v gtimeout >/dev/null 2>&1; then TIMEOUT_CMD="gtimeout $TEST_TIMEOUT"
fi

if [ "${ODAT_TEST_ASSUME_YES:-0}" != "1" ] && [ "${CI:-}" != "true" ]; then
	read -p "This script should be used during the ODAT development ONLY to check if there are no errors. Do you want continue? (Y for Yes)" -n 1 -r
	echo
	if [[ ! $REPLY =~ ^[Yy]$ ]]; then
		echo -e "${C_KO}No check has been done ! ${C_END}"
		exit 0
	fi
fi

mkdir -p "$LOG_DIR"
preflight

declare -a R_STATUS R_CMD R_NOTE
n=0; c_pass=0; c_fail=0; c_unsup=0; c_xpass=0; c_skip=0
for aTest in "${tests[@]}"; do
	n=$((n+1))
	num=$(printf '%03d' "$n")
	profileLookup "$aTest"
	if [ -n "$FILTER" ] && ! echo "$aTest" | grep -Eq -- "$FILTER"; then
		status=SKIP; note="filtered out"
	elif [ "$MATCH_KIND" = "skip" ]; then
		status=SKIP; note="$MATCH_REASON"
	else
		echo -e "\n${C_TITLE}[+] TEST $num: $aTest $VERBOSE${C_END}"
		log="$LOG_DIR/$num.log"
		start=$(date +%s)
		$TIMEOUT_CMD bash -c "$aTest $VERBOSE" > "$log" 2>&1 < /dev/null
		rc=$?
		secs=$(( $(date +%s) - start ))
		tr "\r" "\n" < "$log" | tail -n 15 | cut -c1-300
		failed=0; note="exit $rc, ${secs}s"
		[ "$rc" -ne 0 ] && failed=1
		[ "$rc" -eq 124 ] && note="timeout after ${TEST_TIMEOUT}s"
		if grep -Eq "$TRACEBACK_RE" "$log"; then failed=1; note="$note, Python traceback"; fi
		if [ "$MATCH_KIND" = "unsupported" ]; then
			if [ $failed -eq 1 ]; then status=UNSUPPORTED; else status=XPASS; fi
			note="$note. $MATCH_REASON"
		elif [ $failed -eq 1 ]; then status=FAIL
		else status=PASS
		fi
	fi
	case $status in
		PASS) c_pass=$((c_pass+1)); echo -e "    ${C_OK}OK! ($note)${C_END}" ;;
		FAIL) c_fail=$((c_fail+1)); echo -e "    ${C_KO}KO! ($note)${C_END}" ;;
		UNSUPPORTED) c_unsup=$((c_unsup+1)); echo -e "    ${C_WARN}KO, expected on this database ($note)${C_END}" ;;
		XPASS) c_xpass=$((c_xpass+1)); echo -e "    ${C_WARN}OK, although marked unsupported ($note)${C_END}" ;;
		SKIP) c_skip=$((c_skip+1)) ;;
	esac
	R_STATUS+=("$status"); R_CMD+=("$aTest"); R_NOTE+=("$note")
done

summary="PASS $c_pass, FAIL $c_fail, UNSUPPORTED $c_unsup, XPASS $c_xpass, SKIP $c_skip"
echo -e "\n${C_TITLE}[+] Summary: $summary${C_END}"
for i in "${!R_STATUS[@]}"; do
	case "${R_STATUS[$i]}" in FAIL|XPASS) printf '    %-6s %03d %s (%s)\n' "${R_STATUS[$i]}" $((i+1)) "${R_CMD[$i]}" "${R_NOTE[$i]}" ;; esac
done

if [ -n "$REPORT" ]; then
	{
		echo "### ODAT module tests against $HOST:$PORT ($TARGET)"
		echo
		echo "$summary"
		echo
		echo "| # | Result | Command | Note |"
		echo "|---|---|---|---|"
		for i in "${!R_STATUS[@]}"; do
			cmd="${R_CMD[$i]//|/\\|}"; note="${R_NOTE[$i]//|/\\|}"
			printf '| %03d | %s | `%s` | %s |\n' $((i+1)) "${R_STATUS[$i]}" "$cmd" "$note"
		done
	} > "$REPORT"
fi

if [ $c_fail -gt 0 ]; then
	echo -e "${C_KO}$c_fail test(s) failed. Logs are in $LOG_DIR${C_END}"
	exit 1
fi
echo -e "${C_OK}Done ! ${C_END}"
exit 0
