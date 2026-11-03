# Synthetic native file execution

```erlang
1> put(doctest_file_hit, executed), 1 + 2.
3
2> erlang:error(synthetic_failure).
** exception error: synthetic_failure
```
