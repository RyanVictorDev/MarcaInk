# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_21_140000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "abacate_webhook_events", force: :cascade do |t|
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_abacate_webhook_events_on_event_id", unique: true
  end

  create_table "appointments", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.bigint "artist_id", null: false
    t.bigint "service_id", null: false
    t.string "customer_name", null: false
    t.string "customer_email"
    t.string "customer_phone", null: false
    t.text "notes"
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.string "status", default: "confirmed", null: false
    t.string "source", default: "public", null: false
    t.string "cancel_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "price_cents"
    t.boolean "price_confirmed", default: false, null: false
    t.datetime "reminder_sent_at"
    t.string "tattoo_placement"
    t.string "tattoo_size"
    t.datetime "auto_completed_at"
    t.integer "fee_cents"
    t.index ["artist_id", "starts_at"], name: "index_appointments_on_artist_id_and_starts_at"
    t.index ["artist_id"], name: "index_appointments_on_artist_id"
    t.index ["cancel_token"], name: "index_appointments_on_cancel_token", unique: true
    t.index ["service_id"], name: "index_appointments_on_service_id"
    t.index ["starts_at"], name: "index_appointments_awaiting_reminder", where: "((reminder_sent_at IS NULL) AND ((status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying])::text[])))"
    t.index ["studio_id", "customer_phone"], name: "index_appointments_with_fee", where: "(fee_cents > 0)"
    t.index ["studio_id", "starts_at"], name: "index_appointments_on_studio_id_and_starts_at"
    t.index ["studio_id", "status", "starts_at"], name: "index_appointments_on_studio_status_starts"
    t.index ["studio_id"], name: "index_appointments_on_studio_id"
  end

  create_table "audit_events", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.bigint "user_id"
    t.string "action", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.text "summary", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["studio_id", "created_at"], name: "index_audit_events_on_studio_id_and_created_at"
    t.index ["studio_id"], name: "index_audit_events_on_studio_id"
    t.index ["subject_type", "subject_id", "created_at"], name: "index_audit_events_on_subject"
    t.index ["user_id"], name: "index_audit_events_on_user_id"
  end

  create_table "blocks", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.bigint "artist_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["artist_id"], name: "index_blocks_on_artist_id"
    t.index ["studio_id"], name: "index_blocks_on_studio_id"
  end

  create_table "closed_days", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.date "day", null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.time "starts_at"
    t.time "ends_at"
    t.index ["studio_id", "day"], name: "index_closed_days_on_studio_id_and_day", unique: true
    t.index ["studio_id"], name: "index_closed_days_on_studio_id"
    t.check_constraint "starts_at IS NULL AND ends_at IS NULL OR starts_at IS NOT NULL AND ends_at IS NOT NULL AND ends_at > starts_at", name: "closed_days_window"
  end

  create_table "customer_access_codes", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.string "email", null: false
    t.string "code_digest", null: false
    t.datetime "expires_at", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["studio_id", "email", "created_at"], name: "idx_on_studio_id_email_created_at_8542d38514"
    t.index ["studio_id"], name: "index_customer_access_codes_on_studio_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.bigint "user_id", null: false
    t.bigint "appointment_id", null: false
    t.string "kind", default: "booking", null: false
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["appointment_id"], name: "index_notifications_on_appointment_id"
    t.index ["studio_id"], name: "index_notifications_on_studio_id"
    t.index ["user_id", "created_at"], name: "index_notifications_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_notifications_on_unread_user", where: "(read_at IS NULL)"
  end

  create_table "payments", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.bigint "appointment_id", null: false
    t.bigint "user_id"
    t.integer "amount_cents", null: false
    t.string "method", null: false
    t.string "note"
    t.datetime "paid_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "automatic", default: false, null: false
    t.datetime "reviewed_at"
    t.index ["appointment_id"], name: "index_payments_on_appointment_id"
    t.index ["studio_id", "paid_at"], name: "index_payments_on_studio_id_and_paid_at"
    t.index ["studio_id"], name: "index_payments_on_studio_id"
    t.index ["user_id"], name: "index_payments_on_user_id"
    t.check_constraint "amount_cents >= 0 AND amount_cents < 100000000", name: "payments_amount_range"
    t.check_constraint "method::text = ANY (ARRAY['pix'::character varying, 'cash'::character varying, 'credit'::character varying, 'debit'::character varying, 'other'::character varying]::text[])", name: "payments_method"
  end

  create_table "services", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.string "name", null: false
    t.string "kind", default: "session", null: false
    t.integer "duration_minutes", default: 120, null: false
    t.integer "price_from_cents", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["studio_id"], name: "index_services_on_studio_id"
  end

  create_table "studios", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "timezone", default: "America/Sao_Paulo", null: false
    t.string "phone"
    t.string "address"
    t.string "instagram"
    t.text "cancellation_policy"
    t.integer "cancellation_hours", default: 24, null: false
    t.integer "buffer_minutes", default: 15, null: false
    t.integer "min_booking_hours", default: 24, null: false
    t.string "subscription_status", default: "trialing", null: false
    t.string "plan", default: "solo", null: false
    t.string "abacate_subscription_id"
    t.datetime "trial_ends_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "pending_plan"
    t.string "abacate_customer_id"
    t.string "abacate_checkout_id"
    t.date "current_period_end"
    t.datetime "past_due_since"
    t.jsonb "billing_notices", default: {}, null: false
    t.boolean "auto_complete", default: false, null: false
    t.string "auto_payment_method"
    t.integer "no_show_fee_percent", default: 0, null: false
    t.string "pix_key"
    t.date "auto_digest_sent_on"
    t.index ["abacate_checkout_id"], name: "index_studios_on_abacate_checkout_id", unique: true, where: "(abacate_checkout_id IS NOT NULL)"
    t.index ["abacate_subscription_id"], name: "index_studios_on_abacate_subscription_id", unique: true, where: "(abacate_subscription_id IS NOT NULL)"
    t.index ["slug"], name: "index_studios_on_slug", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.string "email", null: false
    t.string "password_digest", null: false
    t.string "name", null: false
    t.string "role", default: "artist", null: false
    t.string "color", default: "#d97706", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "account_owner", default: false, null: false
    t.boolean "bookable", default: true, null: false
    t.integer "commission_percent"
    t.index ["studio_id", "email"], name: "index_users_on_studio_id_and_email", unique: true
    t.index ["studio_id"], name: "index_users_on_studio_id"
    t.check_constraint "commission_percent IS NULL OR commission_percent >= 0 AND commission_percent <= 100", name: "users_commission_percent_range"
  end

  create_table "working_hours", force: :cascade do |t|
    t.bigint "studio_id", null: false
    t.bigint "artist_id"
    t.integer "day_of_week", null: false
    t.time "opens_at", null: false
    t.time "closes_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["artist_id"], name: "index_working_hours_on_artist_id"
    t.index ["studio_id", "artist_id", "day_of_week"], name: "index_working_hours_unique", unique: true
    t.index ["studio_id"], name: "index_working_hours_on_studio_id"
  end

  add_foreign_key "appointments", "services"
  add_foreign_key "appointments", "studios"
  add_foreign_key "appointments", "users", column: "artist_id"
  add_foreign_key "audit_events", "studios"
  add_foreign_key "audit_events", "users"
  add_foreign_key "blocks", "studios"
  add_foreign_key "blocks", "users", column: "artist_id"
  add_foreign_key "closed_days", "studios"
  add_foreign_key "customer_access_codes", "studios"
  add_foreign_key "notifications", "appointments", on_delete: :cascade
  add_foreign_key "notifications", "studios", on_delete: :cascade
  add_foreign_key "notifications", "users", on_delete: :cascade
  add_foreign_key "payments", "appointments"
  add_foreign_key "payments", "studios"
  add_foreign_key "payments", "users"
  add_foreign_key "services", "studios"
  add_foreign_key "users", "studios"
  add_foreign_key "working_hours", "studios"
  add_foreign_key "working_hours", "users", column: "artist_id"
end
