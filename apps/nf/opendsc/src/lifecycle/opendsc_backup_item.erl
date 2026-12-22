-module(opendsc_backup_item).
-moduledoc "Contract for statically registered backup items.".

-doc "Return the item identifier.".
-callback item() -> atom().

-doc "Return the files contributed by this item, or the original validation error.".
-callback sources(Settings :: map()) ->
    {ok, [#{path := file:filename_all(), relative_path := binary()}]} | {error, term()}.

-doc "Validate a restored record belonging to this item.".
-callback validate_restored(Record :: map()) -> ok | {error, term()}.
