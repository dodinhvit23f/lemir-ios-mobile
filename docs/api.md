# Backend contract

Derived from backend source in November 2026, not from live calls. Where the web
client and a backend disagree, the app follows the backend.

- **Business API** (`API_BASE_URL`): repository `florist`.
- **Auth API** (`AUTH_BASE_URL`): repository `solpyra-authentication`, branch
  `release/prod`.

## Common

Envelope: `{traceId, errorCodes?, extraMessage?, data?}`. Null and empty values
are omitted. Success is any 2xx.

| Situation | Business API | Auth API |
|---|---|---|
| Business error | `extraMessage.error` | `errorCodes: ["ERROR_…"]` |
| Validation | `errorCodes: ["validation_failed"]`, fields in `extraMessage` | field map in `data` |
| Stale version | `extraMessage.conflict` | 404 `ERROR_OPT_001` |
| Bad token | 401 `token_invalid` | 401, or 400 `ERROR_AUTH_004` |

Page requests are 0-based. All times are GMT+7. `+` must be sent as `%2B` in
query strings. Special responses: customer create returns a bare object; product
delete returns 204.

## Date formats

| Use | Format |
|---|---|
| Order and customer bodies, attendance responses and queries | `dd-MM-yyyy'T'HH:mm:ssXXX` |
| Order list query | `dd-MM-yyyy HH:mm:ss` |
| Dashboard, special days | `dd-MM-yyyy` |
| Order export | `dd/MM/yyyy` (`start`, `endDate`) |
| Overtime request | `yyyy-MM-dd'T'HH:mm:ss` |
| Overtime response | ISO-8601 with offset |
| Admin attendance writes | `yyyy-MM-dd'T'HH:mm:ss.SSSXXX` |
| Attendance export | `yyyy-MM-dd HH:mm:ss` |

## Endpoints used

### Auth API

| Endpoint | Notes |
|---|---|
| `/authentication/v1/login`, `/otp/generate`, `/otp/verify`, `/otp/login` | OTP token lasts 3 minutes. A wrong login code is `ERROR_AUTH_004` |
| `/authentication/v1/refresh/token` | Rotates; only one refresh may run at a time |
| `/authentication/v1/verify/token`, `/logout`, `/password/forgot` | The user name must come from verify |
| `/user/v1/facilities`, `/shifts`, `/attendances`, `/attendances/lemir/record`, `/attendances/time-lack`, `/overtimes` | Not available to admins. Attendance writes are asynchronous |
| `/admin/v1/attendances` (+ `/{id}`, `/{id}/shift`, `/record-manual`, `/export`), `/overtimes`, `/shifts`, `/shifts/employees/assign`, `/facilities`, `/facilities/light` | |
| `/admin/v1/employees` (+ `/active`, `/role/{roles}`, `/reset-password`, `/reset-mfa`) | `employeeId` is the login name; list pages are reported 0-based |

### Business API

| Endpoint | Notes |
|---|---|
| `/{admin,sale,florist}/v1/order/list` | Sort by `deliveryStartRange`, `deliveryEndRange` or `orderDate` |
| `/{admin,sale}/v1/order/detail/{code}`, `/create`, `/update`, `/{code}/notify` | Update replaces the record; refetch afterwards |
| `/{admin,sale,florist}/v1/order/status` | The server may adjust the status |
| `/admin/v1/order/export`, `/sale/v1/order/customer/{phone}` | |
| `/file/v1/upload`, `/file/v1/product/upload` | Multipart `file`; JPEG, PNG or GIF, 5 MB |
| `/customer/v1/…` | `list`, `light/list`, `{id}/detail`, `create`, `{id}` |
| `/{admin,sale}/v1/product`, `/{admin,sale}/v1/category/list`, `/admin/v1/category` | Delete toggles `deleted` |
| `/admin/v1/dashboard/{summary,revenue,debit,performance}`, `/{sale,florist}/v1/dashboard/summary` | Range must be under 365 days |
| `/admin/v1/tracking/list`, `/tracking/{id}` | Search matches the editor's name; date filters are broken |
| `/notification/v1/order/subscribe` | Server-sent events; no heartbeat, no replay |

## Rules the app depends on

- **Florists** may change an order only when its current and new status are both
  pending, preliminary, in_process or done_process. The account list sent
  replaces the stored one.
- **Check-in** is in range when `Int(distance) < allowDistance` (haversine,
  R = 6,371,000 m). A reason is required more than 30 minutes before the shift or
  after it ends (`ERROR_ATTENDANCE_020`/`021`).
- **Facility QR codes** may be the web client's JSON or the server's signed token
  (`aud = FACILITY_QR`). The code is never sent to the server.
- **Overtime** is one calendar day per entry, needs a check-out, and must not
  overlap the shift. The client also limits it to one early and one late entry
  per record, 14 days back, 100-character reason.
