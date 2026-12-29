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

ActiveRecord::Schema[8.1].define(version: 2026_12_28_120100) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "achievements", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "user_id", null: false
    t.string "code", null: false
    t.string "period", null: false
    t.datetime "awarded_at", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "level"
    t.datetime "finished_at"
    t.index ["chat_id", "code", "period", "user_id"], name: "index_achievements_on_chat_id_and_code_and_period_and_user_id", unique: true
    t.index ["user_id"], name: "index_achievements_on_user_id"
  end

  create_table "activities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "chat_id", null: false
    t.integer "kind", null: false
    t.integer "amount", default: 1, null: false
    t.integer "source", null: false
    t.bigint "telegram_message_id", null: false
    t.datetime "occurred_at", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id", "kind", "occurred_at"], name: "index_activities_on_chat_id_and_kind_and_occurred_at"
    t.index ["chat_id", "telegram_message_id", "kind"], name: "index_activities_on_chat_id_and_telegram_message_id_and_kind", unique: true
    t.index ["user_id"], name: "index_activities_on_user_id"
  end

  create_table "audio_tracks", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "user_id", null: false
    t.bigint "telegram_message_id", null: false
    t.string "title"
    t.string "performer"
    t.string "file_name"
    t.text "caption"
    t.integer "duration"
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id", "telegram_message_id"], name: "index_audio_tracks_on_chat_id_and_telegram_message_id", unique: true
    t.index ["user_id"], name: "index_audio_tracks_on_user_id"
  end

  create_table "chat_users", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "pseudonym"
    t.string "pseudonym_key"
    t.index ["chat_id", "pseudonym_key"], name: "index_chat_users_on_chat_id_and_pseudonym_key", unique: true, where: "(pseudonym_key IS NOT NULL)"
    t.index ["chat_id", "user_id"], name: "index_chat_users_on_chat_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_chat_users_on_user_id"
  end

  create_table "chats", force: :cascade do |t|
    t.string "telegram_id", null: false
    t.string "telegram_type", null: false
    t.string "title"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "mode", default: 0, null: false
    t.boolean "camerton_enabled", default: false, null: false
    t.date "camerton_digest_sent_on"
    t.boolean "notes_enabled", default: false, null: false
    t.datetime "supergroup_since"
    t.date "points_summary_sent_on"
    t.bigint "guess_archive_for_id"
    t.index ["guess_archive_for_id"], name: "index_chats_on_guess_archive_for_id"
    t.index ["telegram_id"], name: "index_chats_on_telegram_id", unique: true
  end

  create_table "duels", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "challenger_id", null: false
    t.bigint "opponent_id", null: false
    t.integer "stake", null: false
    t.integer "status", null: false
    t.integer "round", null: false
    t.string "challenger_pick"
    t.string "opponent_pick"
    t.bigint "winner_id"
    t.datetime "expires_at", null: false
    t.bigint "telegram_message_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["challenger_id"], name: "index_duels_on_challenger_id"
    t.index ["chat_id"], name: "index_duels_on_chat_id"
    t.index ["opponent_id"], name: "index_duels_on_opponent_id"
  end

  create_table "entries", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "chat_id", null: false
    t.string "message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id", "created_at"], name: "index_entries_on_chat_id_and_created_at"
    t.index ["user_id"], name: "index_entries_on_user_id"
  end

  create_table "guess_games", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "user_id", null: false
    t.bigint "review_id"
    t.bigint "release_id", null: false
    t.bigint "option_release_ids", null: false, array: true
    t.text "review_text", null: false
    t.bigint "chosen_release_id"
    t.boolean "correct"
    t.datetime "answered_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id", "user_id"], name: "index_guess_games_on_chat_id_and_user_id"
    t.index ["release_id"], name: "index_guess_games_on_release_id"
    t.index ["review_id"], name: "index_guess_games_on_review_id"
    t.index ["user_id"], name: "index_guess_games_on_user_id"
  end

  create_table "messages", force: :cascade do |t|
    t.string "content"
    t.integer "role", default: 0, null: false
    t.bigint "chat_id", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "telegram_message_id"
    t.bigint "reply_to_id"
    t.jsonb "reactions", default: {}, null: false
    t.jsonb "reply_snapshot"
    t.index ["chat_id", "telegram_message_id"], name: "index_messages_on_chat_id_and_telegram_message_id", unique: true, where: "(telegram_message_id IS NOT NULL)"
    t.index ["chat_id"], name: "index_messages_on_chat_id"
    t.index ["reply_to_id"], name: "index_messages_on_reply_to_id"
    t.index ["user_id"], name: "index_messages_on_user_id"
  end

  create_table "paged_lists", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "user_id", null: false
    t.bigint "requested_by_id", null: false
    t.string "list", null: false
    t.string "kind"
    t.string "query"
    t.integer "seed"
    t.boolean "show_skips", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_paged_lists_on_chat_id"
    t.index ["requested_by_id"], name: "index_paged_lists_on_requested_by_id"
    t.index ["user_id"], name: "index_paged_lists_on_user_id"
  end

  create_table "points", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "chat_id", null: false
    t.integer "amount", default: 0, null: false
    t.string "reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "giver_id"
    t.bigint "activity_id"
    t.string "reward_key"
    t.index ["activity_id"], name: "index_points_on_activity_id", unique: true
    t.index ["chat_id", "user_id", "reward_key"], name: "index_points_on_chat_id_and_user_id_and_reward_key", unique: true, where: "(reward_key IS NOT NULL)"
    t.index ["chat_id", "user_id"], name: "index_points_on_chat_id_and_user_id"
    t.index ["giver_id", "created_at"], name: "index_points_on_giver_id_and_created_at"
    t.index ["user_id"], name: "index_points_on_user_id"
  end

  create_table "release_shares", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "release_id", null: false
    t.bigint "user_id", null: false
    t.bigint "telegram_message_id", null: false
    t.datetime "shared_at", null: false
    t.datetime "announced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "announcement_telegram_message_id"
    t.index ["chat_id", "announcement_telegram_message_id"], name: "index_release_shares_on_chat_and_announcement", unique: true, where: "(announcement_telegram_message_id IS NOT NULL)"
    t.index ["chat_id", "shared_at"], name: "index_release_shares_on_chat_id_and_shared_at"
    t.index ["chat_id", "telegram_message_id"], name: "index_release_shares_on_chat_id_and_telegram_message_id", unique: true
    t.index ["release_id"], name: "index_release_shares_on_release_id"
    t.index ["user_id"], name: "index_release_shares_on_user_id"
  end

  create_table "release_skips", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "user_id", null: false
    t.bigint "release_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id", "user_id", "release_id"], name: "index_release_skips_on_chat_id_and_user_id_and_release_id", unique: true
    t.index ["release_id"], name: "index_release_skips_on_release_id"
    t.index ["user_id"], name: "index_release_skips_on_user_id"
  end

  create_table "releases", force: :cascade do |t|
    t.string "platform", null: false
    t.string "external_id", null: false
    t.integer "kind", null: false
    t.integer "status", default: 0, null: false
    t.string "url", null: false
    t.string "artist"
    t.string "title"
    t.string "source_title"
    t.string "source_author"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "discogs_master_id"
    t.integer "year"
    t.string "album_title"
    t.string "genres", array: true
    t.string "styles", array: true
    t.datetime "discogs_checked_at"
    t.bigint "merged_into_id"
    t.datetime "cross_links_checked_at"
    t.index ["merged_into_id"], name: "index_releases_on_merged_into_id"
    t.index ["platform", "external_id"], name: "index_releases_on_platform_and_external_id", unique: true
  end

  create_table "review_messages", force: :cascade do |t|
    t.bigint "review_id", null: false
    t.bigint "release_share_id", null: false
    t.bigint "telegram_message_id", null: false
    t.integer "source", null: false
    t.text "text", null: false
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["release_share_id", "telegram_message_id"], name: "index_review_messages_on_share_and_telegram_message", unique: true
    t.index ["review_id"], name: "index_review_messages_on_review_id"
  end

  create_table "review_score_changes", force: :cascade do |t|
    t.bigint "review_id", null: false
    t.integer "from_score", null: false
    t.integer "to_score", null: false
    t.datetime "changed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["review_id"], name: "index_review_score_changes_on_review_id"
  end

  create_table "reviews", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.bigint "release_id", null: false
    t.bigint "user_id", null: false
    t.integer "score"
    t.string "summary"
    t.datetime "scored_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "source", default: 0, null: false
    t.boolean "guessable"
    t.index ["chat_id", "release_id", "user_id"], name: "index_reviews_on_chat_id_and_release_id_and_user_id", unique: true
    t.index ["release_id"], name: "index_reviews_on_release_id"
    t.index ["user_id"], name: "index_reviews_on_user_id"
    t.check_constraint "score >= 1 AND score <= 10", name: "reviews_score_range"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "telegram_updates", force: :cascade do |t|
    t.bigint "update_id", null: false
    t.string "update_type", null: false
    t.jsonb "payload", null: false
    t.integer "status", default: 0, null: false
    t.integer "attempts", default: 0, null: false
    t.text "last_error"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_telegram_updates_on_created_at"
    t.index ["update_id"], name: "index_telegram_updates_on_update_id", unique: true
  end

  create_table "track_notes", force: :cascade do |t|
    t.bigint "audio_track_id", null: false
    t.bigint "user_id", null: false
    t.bigint "telegram_message_id", null: false
    t.integer "source", null: false
    t.text "text", null: false
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["audio_track_id", "telegram_message_id"], name: "index_track_notes_on_audio_track_id_and_telegram_message_id", unique: true
    t.index ["user_id"], name: "index_track_notes_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "telegram_id", null: false
    t.string "username"
    t.string "first_name"
    t.string "last_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["telegram_id"], name: "index_users_on_telegram_id", unique: true
  end

  create_table "year_recap_deliveries", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.integer "year", null: false
    t.jsonb "parts", null: false
    t.integer "sent_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_year_recap_deliveries_on_chat_id"
  end

  create_table "year_recaps", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.integer "year", null: false
    t.jsonb "data", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id", "year"], name: "index_year_recaps_on_chat_id_and_year", unique: true
  end

  add_foreign_key "achievements", "chats"
  add_foreign_key "achievements", "users"
  add_foreign_key "activities", "chats"
  add_foreign_key "activities", "users"
  add_foreign_key "audio_tracks", "chats"
  add_foreign_key "audio_tracks", "users"
  add_foreign_key "chat_users", "chats"
  add_foreign_key "chat_users", "users"
  add_foreign_key "chats", "chats", column: "guess_archive_for_id"
  add_foreign_key "duels", "chats"
  add_foreign_key "duels", "users", column: "challenger_id"
  add_foreign_key "duels", "users", column: "opponent_id"
  add_foreign_key "duels", "users", column: "winner_id"
  add_foreign_key "entries", "chats"
  add_foreign_key "entries", "users"
  add_foreign_key "guess_games", "chats"
  add_foreign_key "guess_games", "releases"
  add_foreign_key "guess_games", "releases", column: "chosen_release_id"
  add_foreign_key "guess_games", "reviews"
  add_foreign_key "guess_games", "users"
  add_foreign_key "messages", "chats"
  add_foreign_key "messages", "messages", column: "reply_to_id"
  add_foreign_key "messages", "users"
  add_foreign_key "paged_lists", "chats"
  add_foreign_key "paged_lists", "users"
  add_foreign_key "paged_lists", "users", column: "requested_by_id"
  add_foreign_key "points", "activities"
  add_foreign_key "points", "chats"
  add_foreign_key "points", "users"
  add_foreign_key "points", "users", column: "giver_id"
  add_foreign_key "release_shares", "chats"
  add_foreign_key "release_shares", "releases"
  add_foreign_key "release_shares", "users"
  add_foreign_key "release_skips", "chats"
  add_foreign_key "release_skips", "releases"
  add_foreign_key "release_skips", "users"
  add_foreign_key "releases", "releases", column: "merged_into_id"
  add_foreign_key "review_messages", "release_shares"
  add_foreign_key "review_messages", "reviews"
  add_foreign_key "review_score_changes", "reviews"
  add_foreign_key "reviews", "chats"
  add_foreign_key "reviews", "releases"
  add_foreign_key "reviews", "users"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "track_notes", "audio_tracks"
  add_foreign_key "track_notes", "users"
  add_foreign_key "year_recap_deliveries", "chats"
  add_foreign_key "year_recaps", "chats"
end
