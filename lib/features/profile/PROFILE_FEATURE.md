# Runtime Odoo Field Discovery — implementation reference

How the Profile feature decides, at runtime, which Odoo fields exist on the
connected server, and reads, displays, edits and writes only those. Covers
Odoo 16, 17, 18, 19 and 20.

**Who this is for:** engineers porting this pattern into another `mobo_*` app
(barcode, expense, todo, event, employees, fleet, inventory, manufacturing).
The apps share one architecture, so the layers below are meant to be lifted
almost verbatim — §11 is the porting checklist. Read §2 and §3 first; they are
the reason the rest of the design looks the way it does.

Reference implementation: `mobo_rental`, on branch `mobo_rental`.

---

## 1. File map

| File | Role |
|---|---|
| `lib/Core/odoo/odoo_version.dart` | Resolves the server's major version. No app-specific content — copy as-is. |
| `lib/Core/odoo/odoo_compat.dart` | Per-release field/write differences. Copy, then add your app's own getters. |
| `lib/Core/services/odoo_session_manager.dart` | `callKwWithCompany` — the RPC transport. **Contains a company-context fix every app needs (§4).** |
| `lib/features/profile/providers/profile_provider.dart` | Discovery, caching, per-field resolution, model routing. |
| `lib/features/profile/pages/profile_detail_screen.dart` | Availability gating in the UI. |

Note the capital `Core/` in this app; barcode uses lowercase `core/`. Adjust
import paths when porting.

---

## 2. The problem this solves

Odoo's `read` and `write` are **all-or-nothing on field names**. Ask for one
field the model does not define and the server rejects the *entire* call — you
do not get the other seven fields back, you get an exception.

That turns a single wrong field name into a blank screen. Concretely, the bugs
this design exists to prevent:

- **`res.partner.mobile` was removed in Odoo 19** (merged into `phone`).
  Sending `mobile` to a 19 server failed the whole partner read, silently
  costing `phone`, `street`, `city`, `zip` and `parent_id` as well.
- **`hr` adds fields to `res.users`** (`work_phone`, `mobile_phone`,
  `additional_note`) that are `related` through `employee_id` and carry the
  *employee's* access rules. `fields_get` reports them as ordinary fields, so
  they pass every filter and then raise `AccessError` on read for a non-HR
  user — again failing the whole profile read.
- **A field can exist but be unwritable.** An `employee_id`-related field on a
  user with no linked employee resolves to an empty recordset; Odoo writes
  nothing and raises nothing. The user edits the value, saves, and it silently
  does not change.

So the app never hardcodes a field list, and never assumes a field's owning
model. It asks the server.

---

## 3. Layer 1 — version resolution (`odoo_version.dart`)

```dart
static Future<OdooRelease> release() async   // major + minor, e.g. 19.5
static Future<int> major() async             // (await release()).major
```

`OdooRelease` carries the minor because **Odoo 20 is developed as `19.5`**: its
server reports `19.5a1+e` until release day, and already has the 20 data model.
Comparing the major alone files it with 19.0, which has a different rental,
partner and ORM-grouping model. `release.isTwentyOrLater` (>= 19.5) is the
answer for both.

Order: the session's recorded `odooSession.serverVersion` → a one-shot
`ir.module.module` `search_read` of `base.latest_version` → `fallbackMajor`
(18).

Three details that matter:

- **`parseRelease` takes the first run of digits** (and the digits after the
  first dot), so `saas~16.3`, `16.0+e`, `17.0-20240101` and `19.5a1+e` all
  resolve correctly. `serverVersion.split('.').first` — which turns `saas~19.5`
  into the unparseable `saas~19` — is not a substitute. String matching like
  `version.contains('17')` misclassifies every other release — don't.
- **Only successful probes are memoized** (in `_resolved`, keyed by
  `serverUrl|database|userId`). The in-flight future in `_discovery` is
  cleared in a `whenComplete`, so it deduplicates *concurrent* callers only.
  An earlier version kept the completed future forever, which pinned the app
  to the fallback for the whole session after one network blip — on a 19
  server that silently misrouted every phone write.
- **No process-wide cache of the version itself.** The provider outlives
  account switches; a cached major would hand the new server the old one's
  field names. `OdooVersion.reset()` is called from `resetState()`.

`ir.module.module` is readable by `base.group_user` on 16–19, so the probe
works for an ordinary user. It runs without company context
(`safeCallKwWithoutCompany`) because the version is a property of the
database.

## 3b. Layer 2 — the compat table (`odoo_compat.dart`)

Most members follow from the release alone. The few that decide which *field* a
request may name — where a field the server lacks fails the whole request — are
verified against the server by `OdooSchema` (`odoo_schema.dart`): a tiny
`fields_get` restricted to the fields in question, once per account, with the
release as the answer until the server has given its own. That keeps the `19.5`
series, SaaS builds between releases and a session stored before a server
upgrade correct. Examples: `usesRentPeriodicity` (`rent_periodicity` vs
`rent_ok`), `partnerHasCompanyFields` (`company_name`, removed in 20) and
`saleLineHasLabel` (`sale.order.line.label`, added in 20).
`OdooCompat.cached` is the same table for code that cannot await.

```dart
final compat = await OdooCompat.current();   // reads the live session, no cache
compat.hasMobileField          // major < 19  — res.partner.mobile exists
compat.userPhoneIsSelfWritable // major >= 19 — phone in SELF_WRITEABLE_FIELDS
compat.userSelfWritableFields  // the set below, + phone on 19
```

`userSelfWritableFields` is `{signature, action_id, company_id, email, name,
image_1920, lang, tz}` plus `phone` on 19. This matters because
**`res.users.write` only takes the same-user sudo bypass when *every* key in
the write is self-writable.** One non-self-writable key and the whole write
falls back to plain ACLs on `res.partner`, which `base.group_user` cannot
write.

Keep every version-dependent decision in this class. An inline `major >= 19`
at a call site is the thing this file exists to stop.

---

## 4. Layer 3 — the transport fix every app needs

In `callKwWithCompany`, the selected company must go **first** in
`allowed_company_ids`:

```dart
ctx['company_id'] = selectedCompany;
final rest = {...allowed}..remove(selectedCompany);
ctx['allowed_company_ids'] = <int>[selectedCompany, ...rest];
```

**Odoo derives `env.company` from `allowed_company_ids[0]` and ignores the
`company_id` context key for that purpose** (`odoo/orm/environments.py` on 19,
`odoo/api.py` on 16–18).

Appending instead of prepending means a user allowed `[1, 3]` who has selected
company 3 runs every request as `env.company = 1`. Anything the server scopes
to the active company then uses the wrong one. The symptom that exposed it
here: `res.users.employee_id` is computed as "the `hr.employee` whose
`user_id` is me **and** whose `company_id == env.company`", so it read back as
`false` for a user who plainly had an employee record — which made the app
reject the employee-backed `work_phone` and silently display the partner's
contact number instead.

**Check this first when porting.** It is a one-line difference with app-wide
blast radius, and it is invisible until a multi-company user picks a company
that is not first in their list.

---

## 5. Layer 4 — field discovery

### 5.1 `_describeFields(model)`

```dart
'model': model, 'method': 'fields_get',
'args': [<String>[], ['type', 'related']],
'kwargs': const {},
```

Returns `Map<fieldName, {type, related}>`. **Throws** on RPC failure rather
than returning empty — "the call failed" and "the model has none of these
fields" must not look identical to the caller.

`related` is requested alongside `type` so a caller can tell a stored column
from a field that proxies another record's. They behave very differently on
write.

**Use `fields_get`, never a search on `ir.model.fields`.** That model grants
`base.group_user` no access at all on 16–19 (`0,0,0,0` in
`base/security/ir.model.access.csv`; only `group_erp_manager` can read it), so
probing it raises `AccessError` for every non-admin. The symptom is a feature
that behaves differently for admin than for an ordinary user on the same
database. `fields_get` reads the model's own registry and needs no such right
— it is what Odoo's own web client uses.

### 5.2 `_resolveProfileFields()` — the `res.users` read list

Discovered, filtered, sorted, cached per account. Three kinds are dropped:

| Dropped | Why |
|---|---|
| every `binary` except `image_1920` | a user carries `image_1920/1024/512/256/128` plus an `avatar_*` for each, all base64 — megabytes for images never shown |
| `one2many` / `many2many` | `groups_id` alone is hundreds of ids |
| anything `related` through `employee_id.` | `fields_get` cannot see that these raise on *read* for a non-HR user (§2) |

**Do not filter on `store`.** Odoo defaults related fields to `store=False`,
and on `res.users` that is every partner-delegated field — `name` and `email`
included.

Fallback behaviour worth preserving: `_fallbackUserFields` (8 fields present
on every release) is **returned but never cached**, on all three fallback
paths, so the next fetch re-probes rather than pinning the session to the
short list.

`fetchUserProfile` also retries once with the short list if the wide read
throws, because a module can add a computed field whose *compute* needs rights
`fields_get` cannot warn about.

### 5.3 `_ensurePartnerFieldsDiscovered()`

Deliberately **separate** from the user-field cache. If it shared that cache's
early return, one transient failure would leave the partner schema unknown for
the rest of the session. It retries on each fetch until it succeeds.

---

## 6. Layer 5 — per-field resolution

Two fields cannot be classified by version alone, because *which model owns
them depends on the individual database*.

### 6.1 Mobile — `_getPartnerMobileFieldName()`

Probe order: **`res.partner` first**, then `res.users`.

1. `res.partner`: `mobile` (only if `compat.hasMobileField`), then
   `mobile_phone`, then `x_studio_mobile_phone`. Custom names are checked
   *after* the standard one so a stray Studio field cannot shadow it.
2. `res.users`: `mobile_phone`, `x_studio_mobile_phone` — this is `hr`'s
   employee-backed field. Without this step the row vanishes on a 19 server
   that plainly has a mobile number.
3. Otherwise null → the row is hidden.

### 6.2 Phone — `_getPhoneFieldName()`

Probe order: **`res.users` first**, then `res.partner`. The asymmetry is
deliberate and is the part most likely to be got wrong on a port:

> `res.partner.phone` survives on every release, so probing the partner first
> would *always* win — and the app would quietly display the contact number
> while Odoo's user form shows the employee's Work Phone. They are different
> fields holding different values.

1. `res.users`: `work_phone`, `x_studio_work_phone`.
2. `res.partner`: `phone`.

### 6.3 The employee guard — applies to both

```dart
if (_isEmployeeBacked(describe) && !await _hasLinkedEmployee()) continue;
```

An `employee_id`-related field on a user with no linked employee writes to an
empty recordset: the value is dropped with no error. Offering that row offers
an edit the server will silently discard, so it counts as "no field".

Gated on the field *actually* being employee-backed, so a plain stored custom
field of the same name is not hidden just because the user is not an employee.

**`continue`, not `break`** — a rejected `work_phone`/`mobile_phone` must not
stop a plain `x_studio_*` field from being found.

`_isEmployeeBacked` accepts both shapes Odoo reports `related` in: a dotted
string (`employee_id.work_phone`) and a list of segments.

### 6.4 Reading a `res.users`-resolved value

`_readUserFieldValue(field)` — a **separate, single-field read**, not part of
the wide one:

> `res.users.read` only takes the same-user sudo path when *every* requested
> field is in `SELF_READABLE_FIELDS`. `hr` puts `work_phone`/`mobile_phone`
> there, so asked for alone they come back for any user; asked for alongside
> the rest of the profile they lose that bypass and fall back to plain ACLs on
> `hr.employee`.

Also note: Odoo returns an empty value as the **bool `false`**, so emptiness
must be tested on the rendered text. `value != 'false'` compares a bool to a
String, never matches, and stores the literal string `"false"`.

---

## 7. Availability gating in the UI

```dart
bool isProfileFieldAvailable(String field)
```

Three-state, and the default matters:

- `mobile` → `hasMobileField ?? true`
- `phone` → `hasPhoneField` (neither has a fixed owner, so neither is in the
  owner map)
- everything else → looked up in `_profileFieldOwner`, then checked against
  that model's discovered set
- **unknown counts as present.** Discovery has not run on first paint, and a
  cached profile should render its rows immediately rather than flashing them
  away and back.

The screen consumes it in three places:

1. `_buildProfileRows` — builds the row list, skipping unavailable fields.
   The inter-row gap belongs *before* each row, so a hidden row takes its
   spacing with it instead of leaving a double gap.
2. `_editableFields()` — the odoo-name → controller map, filtered by
   availability, so a hidden field is neither diffed for unsaved changes nor
   sent on save.
3. The address dialog — each input and each key of its payload is gated, since
   the address is written as one call.

The Address row itself appears when *any* of its six partner fields survives.

---

## 8. Write routing

`saveProfileEdits(changes)` is the single entry point. Callers pass odoo field
names and never decide the model:

1. `mobile` is pulled out first and routed by `_mobileFieldModel`.
2. `phone` is pulled out next and routed by `_phoneFieldModel`.
3. Everything else splits on `compat.userSelfWritableFields`.
4. At most two writes: one `res.users.write`, one `res.partner.write`.
5. **One refetch, in a `finally`.** A save can be *partly* applied — the user
   write commits before a failing partner write — and without the refetch the
   screen keeps showing stale values, re-sends them on every retry, and never
   agrees with the server.

`_preparePartnerUpdatesForServer` renames the canonical `mobile` key to
whatever the server actually has, **guarded on
`_mobileFieldModel == 'res.partner'`**. Without that guard a resolved
`res.users.mobile_phone` could be renamed into a `res.partner` write, which
Odoo rejects wholesale — taking phone, website and job title with it.

Writes throw on failure. There is no silent-swallow path.

---

## 9. Cache scoping — the singleton trap

`ProfileProvider` is registered once in `main.dart` and **outlives every
login, logout, add-account and switch-account**. It is never recreated when
the active account changes.

So every schema answer is scoped to
`_accountKey() = '$serverUrl|$database|$userId'`, compared before use, and
dropped when it changes. The full set that must move together:

```
_profileUserFieldsCache   _profileFieldsAccountKey
_discoveredUserFields     _userFieldsDiscovered
_discoveredPartnerFields  _partnerFieldsDiscovered
_partnerMobileFieldNameCache  _mobileFieldModel
_mobileFieldAccountKey    _mobileFieldResolved   _versionSaysMobileExists
_phoneFieldName  _phoneFieldModel  _phoneFieldAccountKey  _phoneFieldResolved
```

All are cleared in `resetState()`, which also calls `OdooVersion.reset()` and `OdooSchema.reset()`.
**Any new per-server cache must follow the same pattern** — without it,
switching from a 17 account to a 19 one sends a stale field name the new
server rejects, which per §2 fails the entire read.

Known gap: the `user_profile` SharedPreferences blob is **not** account-scoped,
so a cached profile from account A paints briefly on account B until B's fetch
lands. Pre-existing; fix it by keying the cache on `_accountKey()`.

---

## 10. Deliberately not included

- **No offline pending-update queue and no Sync button.** Removed at the
  product owner's request. Writes now throw instead of queueing, which is what
  makes a genuine failure visible. Do not reintroduce one just because a
  sibling app has it.
- **No `forceRefresh` parameter** on `fetchUserProfile`. It existed but was
  never read; every call is a live fetch.

---

## 11. Porting checklist

1. Copy `lib/Core/odoo/odoo_version.dart` as-is. Check your `AppSessionData`
   exposes `serverUrl`, `database`, `userId` and
   `odooSession.serverVersion` — this app's session has no `version` field of
   its own, barcode's does.
2. Copy `odoo_compat.dart`; keep the partner/user block, drop the other app's
   domain-specific getters, add your own.
3. **Apply the `allowed_company_ids` fix (§4) in your session manager.** Do
   this even if you port nothing else.
4. Copy `_accountKey`, `_describeFields`, `_isEmployeeBacked`,
   `_hasLinkedEmployee`, `_readUserFieldValue` — none are profile-specific.
5. Adapt `_resolveProfileFields` / `_ensurePartnerFieldsDiscovered` to your
   models. Keep the three filter rules and the never-cache-the-fallback
   behaviour.
6. For each field whose owning model varies by database, write a resolver on
   the §6 pattern, and decide the probe order by asking: *does the fallback
   field exist on every release?* If yes, probe the other model first, or the
   fallback always wins.
7. Expose one `isProfileFieldAvailable`-style predicate and gate rows,
   controllers and payloads on it.
8. Route writes through one `saveProfileEdits`-style method. Never let the UI
   choose the model.
9. Scope every new cache to `_accountKey()` and clear it in `resetState()`.

## 12. Adding a new field — checklist

1. Does it exist on every supported release? If not, gate it with an
   `OdooCompat` getter, not an inline version check.
2. Which model owns it? Check with `fields_get`; don't assume. If it could be
   `related` through `employee_id` on some databases, it needs the §6.3 guard
   and a `_readUserFieldValue` read.
3. Self-writable on `res.users` on *every* release? Only then add it to
   `userSelfWritableFields`; otherwise it defaults to `res.partner`.
4. Add it to `_profileFieldOwner` (or its own resolver), the read list,
   `_editableFields()`, and `_buildProfileRows`.
5. Scope any new cache per §9.

---

## 13. Debugging a field that shows the wrong value

The fault is almost never in the widget. Work down the layers:

1. **Is it the right field at all?** Turn on Odoo's developer mode and hover
   the field in Odoo's own form — the tooltip gives `Field`, `Model` and
   `Widget`. That is ground truth for what the server stores where.
2. **Which branch did the resolver take?** Log the candidate, its `related`,
   `_isEmployeeBacked`, and the linked-employee answer. A resolver that
   silently falls through to the fallback model looks identical, in the UI, to
   a resolver that worked.
3. **`employee_id` reading `false` for a user who has an employee means
   `env.company` is wrong** — go straight to §4.
4. Remember the wide `res.users` read already returns partner-delegated
   values, so a row can show a *plausible but wrong* number long before you
   suspect the resolver.
