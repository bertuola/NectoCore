# Migration ledger

Every path of OpenDSC at `19c65ec` (the v1.0.0 baseline), with where it goes,
the increment that moves it and its status. The old repositories are archived
when no line is `open`.

Status values: `open`, `moved`, `split`, `retired`.

Generate the first version at M0 with:

```sh
git ls-files | sort | awk '{print "| " $0 " | | | open |"}' >> docs/ledger.md
```

Then fill in Destination and Increment for each line, by directory first
(for example all of `test/alarms/` at once). Each move pull request changes
the lines it closes to `moved`, `split` or `retired`.

| OpenDSC path | Destination | Increment | Status |
| --- | --- | --- | --- |
