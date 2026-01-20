# Pet Tag Development - Task Tracking

## 🎨 Front-end (Flutter App)

### 1) Project & App Architecture

- [ ] สร้าง Flutter project
- [ ] ตั้งค่าโครงสร้างโฟลเดอร์ (screens / widgets / services / models)
- [ ] ตั้งค่า environment (dev / prod)
- [ ] จัดการ dependencies (pubspec.yaml)

**Files:**

- `pubspec.yaml`
- `lib/` directory structure
- `lib/config/` environment files

**Status:** ⚠️ In Progress (Project exists, needs environment setup)

---

### 2) App State & Local Data

- [ ] เลือก state management (Provider / Riverpod / Bloc)
- [ ] ออกแบบ app state (user / pet / device / activity)
- [ ] สร้าง local storage (SQLite / Hive)
- [ ] Map ข้อมูล BLE → Local model → UI model

**Files:**

- `lib/services/storage_service.dart` (✅ SQLite exists)
- `lib/models/` (✅ Models exist)
- State management choice needed

**Status:** ⚠️ Partial (Storage exists, state management needed)

---

### 3) Bluetooth (BLE) Integration

#### 3.1 BLE Core

- [ ] BLE scan
- [ ] Filter device (PetTag-XXX)
- [ ] Connect / disconnect
- [ ] Auto-reconnect
- [ ] Permission handling (iOS / Android)

**Status:** ✅ Mostly Complete (Scan & connect working, auto-reconnect partial)

#### 3.2 BLE Communication

- [ ] UUID mapping
- [ ] Read / write characteristic
- [ ] ส่ง command: SYNC_START
- [ ] ส่ง command: SYNC_STOP
- [ ] รับและประกอบ JSON data (batching)

**Status:** ✅ Complete (UUIDs matched, commands working, JSON parsing working)

#### 3.3 BLE Error Handling

- [ ] Timeout handling
- [ ] Connection drop recovery
- [ ] Retry logic
- [ ] Graceful failure UI

**Status:** ⚠️ Partial (Basic error handling exists, needs improvement)

**Files:**

- `lib/services/ble_service.dart` (✅ Main file)

---

### 4) Onboarding & First-time User Flow

- [ ] Welcome screen
- [ ] Bluetooth permission screen
- [ ] Scan & connect device
- [ ] Create first pet
- [ ] Onboarding success screen
- [ ] Tutorial (scan / sync / view data)
- [ ] Skip tutorial option

**Files to Create:**

- `lib/screens/onboarding/welcome_screen.dart`
- `lib/screens/onboarding/permissions_screen.dart`
- `lib/screens/onboarding/first_pet_screen.dart`
- `lib/screens/onboarding/tutorial_screen.dart`
- `lib/services/shared_prefs_service.dart`

**Status:** ❌ Not Started

---

### 5) Activity & Dashboard UI

- [ ] Daily activity summary
- [ ] Hourly activity breakdown
- [ ] Activity percentage display
- [ ] Activity charts (fl_chart)
- [ ] Date selector
- [ ] Pull-to-refresh
- [ ] Loading / skeleton states
- [ ] Empty states (no data)

**Files:**

- `lib/screens/activity_dashboard.dart` (✅ Exists, needs enhancement)
- `lib/widgets/activity_charts.dart` (✅ Exists, needs enhancement)

**Status:** ⚠️ Partial (Basic implementation exists)

---

### 6) Pet & Device Management

- [ ] Add / edit / delete pet
- [ ] Upload & manage pet photo
- [ ] Bind device ↔ pet
- [ ] Reassign device
- [ ] Handle new / lost device flow

**Files:**

- `lib/screens/pets_list_screen.dart` (✅ Exists)
- `lib/screens/pet_detail_screen.dart` (✅ Exists, has photo upload)
- `lib/services/storage_service.dart` (✅ CRUD exists)

**Status:** ✅ Mostly Complete (Basic features exist, reassign device needed)

---

### 7) Offline Mode & Sync UI

- [ ] แสดงสถานะ offline / online
- [ ] Manual sync button
- [ ] Sync progress UI
- [ ] Sync error & retry UI

**Files:**

- `lib/screens/sync_screen.dart` (✅ Exists, has progress UI)
- Need offline indicator
- Need manual sync trigger

**Status:** ⚠️ Partial (Sync UI exists, offline mode needed)

---

### 8) UX / UI Polish

- [ ] Color scheme
- [ ] Typography
- [ ] Icons
- [ ] Animations & transitions
- [ ] Error messages & retry CTA
- [ ] Dark / light mode (optional)

**Files:**

- `lib/main.dart` (✅ Dark theme exists)
- All screen files need polish

**Status:** ⚠️ Partial (Basic theme exists, needs polish)

---

### 9) Front-end Testing & QA

- [ ] Fresh install test
- [ ] BLE stability test
- [ ] UX flow testing
- [ ] Edge case testing
- [ ] Multi-device testing

**Status:** ❌ Not Started

---

### 10) Front-end Production Readiness

- [ ] App metadata
- [ ] Screenshots
- [ ] App icon
- [ ] App signing
- [ ] TestFlight / Internal testing
- [ ] Store submission

**Status:** ❌ Not Started

---

## 🧠 Back-end (Server / Supabase)

### 1) Backend Setup & Environment

- [ ] เลือก backend (Supabase)
- [ ] สร้าง project (dev / prod)
- [ ] ตั้งค่า environment variables
- [ ] API key & security config

**Status:** ❌ Not Started

---

### 2) Database Design & Schema

- [ ] ออกแบบ tables: users
- [ ] ออกแบบ tables: pets
- [ ] ออกแบบ tables: devices
- [ ] ออกแบบ tables: activity_data
- [ ] ออกแบบ tables: sync_logs
- [ ] Primary / Foreign keys
- [ ] Index สำหรับ activity queries
- [ ] Data retention rules

**Schema Plan:**

```sql
-- Users table
users: id, email, created_at, updated_at

-- Pets table
pets: id, user_id, tag_id, pet_name, tag_name, image_url, created_at, updated_at

-- Devices table (optional, for tracking)
devices: id, tag_id, user_id, device_name, last_seen, created_at

-- Activity data table
activity_data: id, pet_id, timestamp, sleep, rest, walk, run, synced_at

-- Sync logs table
sync_logs: id, pet_id, sync_start, sync_end, records_synced, status, error_message
```

**Status:** ❌ Not Started

---

### 3) Authentication & User Management

- [ ] Email / password login
- [ ] OAuth (Google / Apple)
- [ ] Session management
- [ ] Token refresh
- [ ] Logout flow

**Files to Create:**

- `lib/services/auth_service.dart`

**Status:** ❌ Not Started

---

### 4) Data Sync & API Logic

- [ ] API upload activity data
- [ ] API fetch activity data
- [ ] Timestamp-based merge
- [ ] Conflict resolution
- [ ] Idempotent sync
- [ ] Retry & failure handling

**Files to Create:**

- `lib/services/api_service.dart`
- `lib/services/sync_service.dart`

**Status:** ❌ Not Started

---

### 5) Security & Access Control

- [ ] Row Level Security (RLS)
- [ ] User-pet-device ownership rules
- [ ] Rate limiting (if needed)
- [ ] Data validation

**Status:** ❌ Not Started

---

### 6) Offline & Reliability Support

- [ ] Sync status tracking
- [ ] Partial sync recovery
- [ ] Duplicate data prevention
- [ ] Background job handling

**Status:** ❌ Not Started

---

### 7) Logging & Analytics

- [ ] Auth error logging
- [ ] Sync failure logging
- [ ] BLE-related error logs (from app)
- [ ] Basic usage analytics
- [ ] Performance metrics

**Status:** ❌ Not Started

---

### 8) Monitoring & Ops

- [ ] Health checks
- [ ] Error alerts
- [ ] Environment separation (staging / prod)
- [ ] Backup & restore plan

**Status:** ❌ Not Started

---

### 9) Back-end Testing

- [ ] API unit tests
- [ ] Integration tests (App ↔ Backend)
- [ ] Load test (activity data volume)
- [ ] Edge case testing

**Status:** ❌ Not Started

---

### 10) Documentation

- [ ] API documentation
- [ ] Database schema doc
- [ ] Sync flow diagrams
- [ ] Known limitations

**Status:** ❌ Not Started

---

## 📊 Overall Progress Summary

### Front-end Progress

- ✅ **Complete:** 1/10 sections (BLE Communication mostly done)
- ⚠️ **In Progress:** 6/10 sections
- ❌ **Not Started:** 3/10 sections

**Estimated Completion:** 40% (Core features working, polish needed)

### Back-end Progress

- ✅ **Complete:** 0/10 sections
- ⚠️ **In Progress:** 0/10 sections
- ❌ **Not Started:** 10/10 sections

**Estimated Completion:** 0% (Not started)

---

## 🎯 Next Priority Tasks

### Immediate (Week 1-2)

1. ✅ Complete onboarding flow (Front-end #4)
2. ❌ Set up Supabase backend (Back-end #1)
3. ❌ Design database schema (Back-end #2)

### Short-term (Week 3-4)

1. ❌ Implement authentication (Back-end #3)
2. ❌ Create API service (Back-end #4)
3. ⚠️ Polish UI/UX (Front-end #8)

### Medium-term (Week 5-6)

1. ❌ Complete offline mode (Front-end #7)
2. ❌ Add security & access control (Back-end #5)
3. ⚠️ Testing & QA (Front-end #9, Back-end #9)

---

## 📝 Notes

- Current app uses SQLite locally - need to add Supabase sync layer
- BLE communication is working with ESP32 mock device
- Need to test with STM32WB once hardware is ready
- Onboarding flow needs to be added before production
- Server integration is critical for multi-device sync

---

**Last Updated:** [Date will be updated when tasks are completed]

**Legend:**

- ✅ Complete
- ⚠️ In Progress / Partial
- ❌ Not Started
