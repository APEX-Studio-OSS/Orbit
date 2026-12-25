# Orbit by APEX Studio — Product guide

## Start a SQL chat

Orbit opens in SQL mode with no sample database on a fresh install. You can read or draft SQL before saving anything. Creating your first table creates **Workspace**. To choose another name, open **Databases** in the sidebar, tap **+** and select the new database before creating a table.

Try the [first query example](https://apexstudiooss.com/store/orbit/support/#example) in an empty database. Open **Design → books → Rows**, change the title and tap **Save**. Run the same query again in SQL chat. The new result shows your edit and the earlier result keeps the original title.

Use the pencil or the optional Android **Start Chat** Quick Settings tile to begin a fresh chat. A new process also starts with an empty chat. Returning to a running task resumes it. Blank chats stay out of history.

The sidebar groups conversations by local date. Search by title, draft SQL or a previous statement. Opening a chat never runs SQL. A dot marks unfinished work. If **Choose Draft** appears, select the SQL draft or the Design entry for the database you want.

## Run a statement

Use **Run**, Ctrl+Enter or Cmd+Enter to submit one statement. Enter adds a newline. The field grows to at most six lines, then scrolls. Pasting into the field leaves the text ready to edit. Use single quotes for text and double quotes for identifiers.

Preview the rows you plan to change with a `SELECT` first. Orbit asks for confirmation before dropping a table, deleting matching rows or updating multiple rows with SQL. Cancelling keeps the draft. Use **Stop** to interrupt a running read. Once a commit starts, wait for the outcome.

Expand a result to inspect or copy the captured rows and headings. SQL `NULL`, the text `'NULL'`, empty text and numbers are distinct. If the first row exceeds the [preview limit](#sql-limits), select fewer columns or shorten a text expression. If the preview ends early, narrow the result with a filter.

When a query fails, read the original error and the local guidance together. **Return SQL To Draft** brings an eligible statement back to the editor. Review any suggested name before running the statement again.

### SQL limits

SQL chat supports a subset of SQLite. Each statement can contain up to **32 KiB** of UTF-8 text.

| Task | Supported SQL |
| --- | --- |
| Read rows | `SELECT` |
| Add one row | `INSERT INTO … VALUES` or `INSERT INTO … DEFAULT VALUES` |
| Change or remove rows | `UPDATE` or `DELETE` with a top-level `WHERE` clause |
| Change the schema | `CREATE TABLE`, `ALTER TABLE` with `ADD` or `RENAME`, and `DROP TABLE` |

Each database supports up to **32 tables** with **32 columns** per table. Result previews stop at **100 rows** or **64 KiB** of JSON-encoded row data, whichever comes first.

Scripts, user-managed transactions, attached databases, pragmas, triggers, custom indexes and binary results are unsupported. See [SQLite connections and limits](architecture.md#sqlite-connections-and-limits) for execution and storage limits.

### Local commands

Orbit handles these commands separately from SQLite. Quote names that contain spaces.

| Example | Effect |
| --- | --- |
| `SHOW DATABASES;` | List available databases and identify the active one. |
| `CREATE DATABASE Library;` | Create a database. An existing selection stays active. |
| `USE "Reading Club";` | Switch this chat to the named database. |
| `SELECT DATABASE();` | Show the active name, or `NULL` before the first database is created. |
| `SHOW TABLES;` | List visible tables. |
| `DESCRIBE books;` | Inspect column types, keys, nullability, defaults and references. |

## Design tables

Switch to **Design** and choose **New Table**. Enter a table name and the first column name. Use **Add Column** for more fields. Expand a column’s options to choose its type and set rules such as **Primary Key**, **Required** or **Unique**. Choose **Create Table** to save the definition.

On the map, drag a card by its grip or tap the grip and use the directional controls. Choose **Done** to finish moving. Pinch to zoom or use **Fit All Tables**. Tap a table to edit it. **Columns** shows the definition. **Rows** shows stored and pending records. Use **Compare Rows** for a grid view.

- Expand a row and tap a value to edit it. Tab and Shift+Tab move between editable fields. Escape cancels the active edit. Shift+Enter inserts a line break in text. Where offered, **Empty Text**, **Set NULL** and **Use Default** have different effects. Only an insert can omit a field to use its default.
- A table can accept inserts without a key. Updating or deleting a stored row needs a complete, non-null primary or qualifying unique key. **Choose Key** checks existing columns for missing or repeated values. An eligible selection proposes **Required** and **Unique** while preserving its name and type.
- To link a column, choose a table and a matching primary or unique column. A solid line marks a stored relationship and a dashed line a proposed one. Tap the link to inspect its endpoints. A linked field lets you choose a parent record by its key.
- Use **Delete Row** on an expanded, editable record to stage removal. **Undo** and **Redo** apply to pending edits. **Save** applies supported changes to the current table together. Review any loss warning before confirming. If validation fails, correct the draft and try again. If the save is unconfirmed, use **Check Result** before repeating the change.

## Manage chats and databases

Tap the database name in the workspace to switch within a chat. Each database keeps its own unsent SQL and selection. Earlier results keep their original labels. Reusing a database name does not reconnect an old draft.

Long-press a chat, use its accessibility actions or press Shift+F10 to rename or delete it. **Delete Chat** removes the conversation across databases, including SQL drafts and result snapshots. Applied database changes and activity totals remain. If **Keep Unfinished Designs** is selected, return to the original database and open the retained draft in the sidebar. Clearing the option also deletes those designs and their undo history.

Open **Databases** from the sidebar to manage recent and archived databases. Estimated storage includes the database file and its current SQLite sidecars. Use **+** to create a database, or the menu beside a name to rename, archive or restore it. Restore an archived database before selecting it again.

Permanent deletion is available for archived databases. Both choices remove the tables and any recovery copy. Activity totals remain.

| Choice | History and unfinished work |
| --- | --- |
| **Delete Permanently** | Keeps private copies read-only. |
| **Delete And Remove Private Copies** | Also removes the associated history, drafts and undo state. |

When available, **Recover unavailable database copies** lets you copy individual values or remove remaining copies after confirmation. If a write is unresolved, reopen the original database so Orbit can check the outcome first.

## Settings and privacy

Tap your name or **Add Name** to edit the optional display name. Tap the portrait to choose and crop a local picture or remove Orbit’s copy. The original file stays unchanged. A planet appears when there is no picture.

Activity shows all-time attempts, active days, current streak and longest streak. The current streak can end today or yesterday. The chart covers 52 Monday-based weeks, including the current partial week. Choose **Daily** or **Weekly**, then select a date or week. You can also use the date picker, arrow keys or screen reader adjustments. Completed queries, recorded SQL errors and applied changes count. Draft edits, navigation, cancellations and rollbacks do not.

**About** displays the installed version and build. The APEX Studio credit, **Privacy Policy**, **Help & Support** and **Terms & Conditions** open in an external browser. If the browser cannot launch, use **Copy Link**. The pages require web access. **Licenses** opens a local list of packages and their notices.

Copied text goes to the system clipboard. Use fictional data for practice. **Clearing storage, uninstalling Orbit or losing the device can erase your only copy.** Orbit creates [internal checkpoints](architecture.md#how-writes-recover) for some schema changes. You cannot use them to restore deleted work. See the [privacy policy](../PRIVACY.md) for details about storage and deletion.
