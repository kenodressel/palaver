# Glossary Export Format (v1)

Palaver writes a read-only, versioned export of its glossary alongside `glossary.json` whenever the glossary changes, so other local apps (such as [Sabbel](https://github.com/kenodressel/sabbel)) can reuse confirmed spelling mappings without duplicating them.

## Location

- **File:** `~/.config/palaver/glossary-export.json` (or `$XDG_CONFIG_HOME/palaver/glossary-export.json`)
- **Local API:** `GET /api/glossary/export`

The file is replaced atomically (`glossary-export.json.tmp` → rename), so readers never observe a half-written file.

## Schema (`version: 1`)

```json
{
  "version": 1,
  "source": "palaver",
  "updated_at": "2026-12-18T11:30:00+01:00",
  "entries": [
    {
      "term": "Databricks",
      "variants": ["Data Bricks", "Databrix"],
      "note": "Analytics platform"
    }
  ]
}
```

### Fields

- `version` *(integer)*: Schema version. Currently `1`. Breaking changes bump this integer.
- `source` *(string)*: Always `"palaver"`.
- `updated_at` *(string)*: ISO-8601 timestamp with local offset when the export was written.
- `entries` *(array of objects)*: Sorted case-insensitively by `term`.
  - `term` *(string)*: The canonical spelling.
  - `variants` *(array of strings)*: Confirmed misheard spellings that should map to `term` (may be empty for vocabulary-only terms).
  - `note` *(string, optional)*: Present only when the user added a note.

Internal fields (term IDs, pending suggestions, rejected keys) are intentionally omitted. Consumers should ignore unknown top-level or entry fields for forward compatibility within `version: 1`.
