# Research: Archive Check Cleanup

## Historical documents

**Decision**: Move the existing 42 fixture documents unchanged to their
corresponding archive paths.

**Rationale**: The target archive does not yet contain those documents in this
checkout; deleting the fixture copies would lose the only tracked copies.

**Alternative**: Delete the fixture files and assume the archive already
contains them. Rejected because the assumption is false.

## Inventory coverage

**Decision**: Retain the five live paths and both existing membership and
existence checks, removing only the historical paths.

**Rationale**: This preserves coverage of live documentation without retaining
archived documents as test inputs.

**Alternative**: Delete the entire design material check. Rejected because it
would remove coverage of live documents.
