#!/usr/bin/env bash
# stall-report.sh SECONDS
#
# After SECONDS, print what every julia process of the calling shell is waiting
# for, and stop them. Started in the background before the tests: a stalled job
# then fails and says where it is stuck, instead of being cancelled at its time
# limit without a word (run 51025265293 stood still for 55 minutes in a
# precompile on macOS). Kill it when the tests are done. Linux and macOS only.
set -u
sleep "$1" >/dev/null 2>&1 &
nap=$!
trap 'kill "$nap" 2>/dev/null; exit 0' TERM
wait "$nap" || exit 0

# pid, parent, elapsed and CPU time, state and command of each julia process
# below the shell that started this script. Never another one: the script stops
# what it finds.
julias() {
    # One -o per column: macOS reads `-o pid=,ppid=` as one column named ",ppid=".
    ps -axww -o pid= -o ppid= -o etime= -o time= -o stat= -o command= | awk -v root="$PPID" '
        { line[$1] = $0; parent[$1] = $2; exe[$1] = $6 }
        END {
            for (p in line) {
                if (exe[p] !~ /(^|\/)julia$/) continue
                for (q = p; q in parent && q != root; q = parent[q]);
                if (q == root) print line[p]
            }
        }'
}
pids() { julias | awk '{ print $1 }'; }
# Those started by another julia: precompile workers and the test process.
children() { julias | awk '{ parent[$1] = $2 } END { for (p in parent) if (parent[p] in parent) print p }'; }

echo "::error::The tests are not done after $1 seconds. The log says what each julia process is waiting for."
echo "== julia processes (pid, parent, elapsed, CPU time, state, command)"
julias | cut -c1-600
# Julia answers this signal with the stack of the running task and carries on.
if [ "$(uname)" = Darwin ]; then ask=INFO; else ask=USR1; fi
for pid in $(pids); do kill -"$ask" "$pid"; done
sleep 5
if [ "$(uname)" = Darwin ]; then
    # Native stacks, also of a process that no longer answers signals.
    for pid in $(pids); do echo "== sample of $pid"; sample "$pid" 1 -mayDie 2>&1 | head -200; done
fi
# Pkg prints what a precompile worker wrote only once that worker has failed, so
# stop the workers first and give their parent time to print.
for pid in $(children); do kill -QUIT "$pid"; done
sleep 20
for pid in $(pids); do kill -QUIT "$pid"; done
