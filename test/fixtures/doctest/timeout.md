# Intentional unbounded example

The proof test owns and terminates this isolated worker after its deadline.
This is a negative fixture, not a runnable user instruction.

```erlang
1> Parent ! {doctest_started, self()}, receive never -> ok end.
ok
```
