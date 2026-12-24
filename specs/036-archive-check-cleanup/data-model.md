# Data Model: Archive Check Cleanup

- **Historical document**: an archive-relative path and its unchanged bytes.
  Exactly 42 currently appear in the documentation-design fixture.
- **Live design material**: an inventory path that must belong to the five
  existing live documents and resolve to a regular file.
- **Live contract**: an existing management, Spec Kit or interop fixture whose
  location, content and consumer assertions remain unchanged.

There are no persistent runtime state transitions.
