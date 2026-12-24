# Validation: Archive Check Cleanup

1. Verify the 42 archive documents match the original fixture bytes and the
   fixture paths are gone.
2. Run the focused governance example test and retained Spec Kit, interop and
   management contract readers. Report pre-existing failures separately.
3. Run `scripts/check.sh full` in an isolated checkout and report counts.
4. Verify the five live design documents remain covered and the ledger lists
   the removed checks.
