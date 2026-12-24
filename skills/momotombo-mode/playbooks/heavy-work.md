# Heavy work

Local sessions on macOS only: skip this when `CLAUDE_CODE_REMOTE` is `true`. For a build, a simulator, a full test suite, or several agents.

**Outcome:** the Mac stays usable, and the user knows once, with numbers, what is loading it and what to do.

1. **Measure** right before the heavy step:

   ```bash
   sysctl -n kern.memorystatus_vm_pressure_level   # 1 normal, 2 warning, 4 critical
   sysctl -n vm.swapusage
   sysctl -n vm.loadavg hw.logicalcpu
   ps -Amcxo rss,pcpu,pid,comm | head -12          # most memory first (rss in KB)
   ps -Arcxo pcpu,rss,pid,comm | head -8           # most CPU first
   ```

   It is saturated when the pressure level is 2 or more, or the 5-minute load average (the second number) is above the number of CPUs. If not, go on and say nothing.
2. **Warn once per session.** If you already did, go on with the user's earlier answer. Name what is loading the Mac in plain words, with its memory or CPU.
3. **Offer the way out** that `harness cloud check` gives for this project:
   - **Nube**: propose moving the task and give the command ready to paste, `claude --cloud "<the whole task, with what is already decided>"`. Say what isn't on GitHub yet (the check lists it): the cloud starts from the pushed branch.
   - **Mixto**: say which part of this task can go to the cloud, with its command, and which part stays on the Mac.
   - **Solo Mac**: say which processes would free the most, and what closing each one costs.
4. **Wait for the answer** before the heavy step. Close only what you started; anything else is the user's, so ask. If they want to go on here, run one heavy thing at a time.

**Stop:** when the user chose, or the Mac wasn't saturated.
