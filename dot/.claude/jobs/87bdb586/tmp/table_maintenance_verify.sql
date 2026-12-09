-- ============================================================================
-- app:table-maintenance 動作確認用テストデータ投入SQL
-- ============================================================================
-- 対象: TableMaintenanceService::doMaintenance() が削除するテーブル群
--   - audits                 : created_at < now()->subDays(30)->startOfDay()
--   - answer_analyses        : created_at < now()->subDays(60)->startOfDay()
--   - delivered_users        : deliveries.status='delivered' AND deliveries.updated_at < CURDATE()-60日
--   - excluded_users         : 同上
--   - point_grant_waitings   : 同上 AND status IN ('granted','rejected')
--   - answers                : 同上 AND point_grant_waitings/answer_analyses に紐付くレコードなし
--
-- 実行方法:
--   make docker/db でMySQLに接続し、このファイルの内容を実行
--   （または `make docker/ssh/app` 内から `mysql -h... < table_maintenance_verify.sql` 等）
--
-- 実行後 `php artisan app:table-maintenance` を実行し、末尾の確認SELECTで
-- 「削除される想定」の行が消え、「残る想定」の行が残っていることを確認する。
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. マスタデータのID解決（seed済みであることが前提）
-- ----------------------------------------------------------------------------
SET @survey_type_general    := (SELECT id FROM survey_types WHERE name = 'general' LIMIT 1);
SET @device_type_pc         := (SELECT id FROM device_types WHERE name = 'pc' LIMIT 1);
SET @answer_type_full       := (SELECT id FROM answer_types WHERE name = 'full' LIMIT 1);
SET @answer_device_type_pc  := (SELECT id FROM answer_device_types WHERE name = 'pc' LIMIT 1);

-- ----------------------------------------------------------------------------
-- 1. survey（deliveriesの親として1件作成）
-- ----------------------------------------------------------------------------
INSERT INTO surveys
  (survey_uuid, survey_type_id, name, question, full_answer_point_id, full_answer_point_value, status, priority, created_at, updated_at)
VALUES
  (UUID(), @survey_type_general, 'table-maintenance検証用調査', '[]', 1, 100, 'checked', 1, NOW(), NOW());
SET @survey_id := LAST_INSERT_ID();

-- ----------------------------------------------------------------------------
-- 2. deliveries（3パターン）
-- ----------------------------------------------------------------------------
-- A: 配信完了・更新日が65日前 → 削除条件を満たす（delivered_users等の削除対象になる）
INSERT INTO deliveries
  (survey_id, status, start_at, is_web_published, device_type_id, created_at, updated_at)
VALUES
  (@survey_id, 'delivered', NOW() - INTERVAL 70 DAY, 1, @device_type_pc, NOW() - INTERVAL 70 DAY, NOW() - INTERVAL 65 DAY);
SET @delivery_old := LAST_INSERT_ID();

-- B: 配信完了・更新日が10日前 → 60日以内なので削除対象外
INSERT INTO deliveries
  (survey_id, status, start_at, is_web_published, device_type_id, created_at, updated_at)
VALUES
  (@survey_id, 'delivered', NOW() - INTERVAL 15 DAY, 1, @device_type_pc, NOW() - INTERVAL 15 DAY, NOW() - INTERVAL 10 DAY);
SET @delivery_recent := LAST_INSERT_ID();

-- C: 配信中（delivered以外）・更新日は90日前 → 日付は古いがstatusがdeliveredでないため削除対象外
INSERT INTO deliveries
  (survey_id, status, start_at, is_web_published, device_type_id, created_at, updated_at)
VALUES
  (@survey_id, 'delivering', NOW() - INTERVAL 95 DAY, 1, @device_type_pc, NOW() - INTERVAL 95 DAY, NOW() - INTERVAL 90 DAY);
SET @delivery_not_delivered := LAST_INSERT_ID();

-- ----------------------------------------------------------------------------
-- 3. delivered_user_files / delivered_users
-- ----------------------------------------------------------------------------
INSERT INTO delivered_user_files (delivery_id, name, count, created_at, updated_at)
VALUES (@delivery_old, 'delivered_old.csv', 1, NOW(), NOW());
SET @duf_old := LAST_INSERT_ID();
INSERT INTO delivered_users (delivered_user_file_id, user_id, created_at)
VALUES (@duf_old, 900001, NOW());
-- ↑ 削除される想定（delivery_old が delivered かつ 60日超過）

INSERT INTO delivered_user_files (delivery_id, name, count, created_at, updated_at)
VALUES (@delivery_recent, 'delivered_recent.csv', 1, NOW(), NOW());
SET @duf_recent := LAST_INSERT_ID();
INSERT INTO delivered_users (delivered_user_file_id, user_id, created_at)
VALUES (@duf_recent, 900002, NOW());
-- ↑ 残る想定（60日以内）

INSERT INTO delivered_user_files (delivery_id, name, count, created_at, updated_at)
VALUES (@delivery_not_delivered, 'delivered_not_delivered.csv', 1, NOW(), NOW());
SET @duf_not_delivered := LAST_INSERT_ID();
INSERT INTO delivered_users (delivered_user_file_id, user_id, created_at)
VALUES (@duf_not_delivered, 900003, NOW());
-- ↑ 残る想定（deliveredではない）

-- ----------------------------------------------------------------------------
-- 4. excluded_user_files / excluded_users
-- ----------------------------------------------------------------------------
INSERT INTO excluded_user_files (delivery_id, name, count, created_at, updated_at)
VALUES (@delivery_old, 'excluded_old.csv', 1, NOW(), NOW());
SET @euf_old := LAST_INSERT_ID();
INSERT INTO excluded_users (excluded_user_file_id, user_id, created_at, updated_at)
VALUES (@euf_old, 900001, NOW(), NOW());
-- ↑ 削除される想定

INSERT INTO excluded_user_files (delivery_id, name, count, created_at, updated_at)
VALUES (@delivery_recent, 'excluded_recent.csv', 1, NOW(), NOW());
SET @euf_recent := LAST_INSERT_ID();
INSERT INTO excluded_users (excluded_user_file_id, user_id, created_at, updated_at)
VALUES (@euf_recent, 900002, NOW(), NOW());
-- ↑ 残る想定

-- ----------------------------------------------------------------------------
-- 5. answers / point_grant_waitings / answer_analyses
--    （delivery_old = delivered & 65日前 の配下に5パターン用意）
-- ----------------------------------------------------------------------------

-- A1: 関連レコードなし → 削除される想定
INSERT INTO answers (delivery_id, answer_type_id, user_id, answer_data, created_at)
VALUES (@delivery_old, @answer_type_full, 910001, '{}', NOW() - INTERVAL 65 DAY);
SET @answer_a1 := LAST_INSERT_ID();

-- A2: point_grant_waiting(status=granted)あり、answer_analysisなし
--     → PGWは削除条件を満たすため削除される想定。PGWが消えた後はanswerも紐付き無しとなり削除される想定
INSERT INTO answers (delivery_id, answer_type_id, user_id, answer_data, created_at)
VALUES (@delivery_old, @answer_type_full, 910002, '{}', NOW() - INTERVAL 65 DAY);
SET @answer_a2 := LAST_INSERT_ID();
INSERT INTO point_grant_waitings (answer_id, status, user_id, point_id, point_value, created_at, updated_at)
VALUES (@answer_a2, 'granted', 910002, 1, 100, NOW() - INTERVAL 65 DAY, NOW() - INTERVAL 65 DAY);

-- A3: point_grant_waiting(status=waiting)あり → waitingは削除対象外なのでPGW・answerともに残る想定
INSERT INTO answers (delivery_id, answer_type_id, user_id, answer_data, created_at)
VALUES (@delivery_old, @answer_type_full, 910003, '{}', NOW() - INTERVAL 65 DAY);
SET @answer_a3 := LAST_INSERT_ID();
INSERT INTO point_grant_waitings (answer_id, status, user_id, point_id, point_value, created_at, updated_at)
VALUES (@answer_a3, 'waiting', 910003, 1, 100, NOW() - INTERVAL 65 DAY, NOW() - INTERVAL 65 DAY);

-- A4: answer_analysis(created_at=70日前)あり、PGWなし
--     → analysisは60日超過のため削除される想定。消えた後answerも紐付き無しとなり削除される想定
INSERT INTO answers (delivery_id, answer_type_id, user_id, answer_data, created_at)
VALUES (@delivery_old, @answer_type_full, 910004, '{}', NOW() - INTERVAL 65 DAY);
SET @answer_a4 := LAST_INSERT_ID();
INSERT INTO answer_analyses (answer_device_type_id, answer_source_id, answer_id, created_at)
VALUES (@answer_device_type_pc, NULL, @answer_a4, NOW() - INTERVAL 70 DAY);

-- A5: answer_analysis(created_at=5日前)あり → 60日以内なのでanalysis・answerともに残る想定
INSERT INTO answers (delivery_id, answer_type_id, user_id, answer_data, created_at)
VALUES (@delivery_old, @answer_type_full, 910005, '{}', NOW() - INTERVAL 65 DAY);
SET @answer_a5 := LAST_INSERT_ID();
INSERT INTO answer_analyses (answer_device_type_id, answer_source_id, answer_id, created_at)
VALUES (@answer_device_type_pc, NULL, @answer_a5, NOW() - INTERVAL 5 DAY);

-- B1: delivery_recent配下・関連レコードなし → 60日以内なので残る想定
INSERT INTO answers (delivery_id, answer_type_id, user_id, answer_data, created_at)
VALUES (@delivery_recent, @answer_type_full, 910006, '{}', NOW() - INTERVAL 10 DAY);
SET @answer_b1 := LAST_INSERT_ID();

-- C1: delivery_not_delivered配下・関連レコードなし → deliveredでないため残る想定
INSERT INTO answers (delivery_id, answer_type_id, user_id, answer_data, created_at)
VALUES (@delivery_not_delivered, @answer_type_full, 910007, '{}', NOW() - INTERVAL 90 DAY);
SET @answer_c1 := LAST_INSERT_ID();

-- ----------------------------------------------------------------------------
-- 6. audits
-- ----------------------------------------------------------------------------
INSERT INTO audits (event, auditable_type, auditable_id, created_at, updated_at)
VALUES ('created', 'App\\Models\\Delivery', @delivery_old, NOW() - INTERVAL 35 DAY, NOW() - INTERVAL 35 DAY);
-- ↑ 削除される想定（30日超過）

INSERT INTO audits (event, auditable_type, auditable_id, created_at, updated_at)
VALUES ('created', 'App\\Models\\Delivery', @delivery_recent, NOW() - INTERVAL 10 DAY, NOW() - INTERVAL 10 DAY);
-- ↑ 残る想定（30日以内）

-- ----------------------------------------------------------------------------
-- 7. 投入結果の確認用SELECT（バッチ実行前後で比較する）
-- ----------------------------------------------------------------------------
SELECT 'delivered_users'    AS table_name, id, user_id FROM delivered_users    WHERE user_id IN (900001, 900002, 900003)
UNION ALL
SELECT 'excluded_users',     id, user_id FROM excluded_users     WHERE user_id IN (900001, 900002)
UNION ALL
SELECT 'answers',            id, user_id FROM answers            WHERE user_id BETWEEN 910001 AND 910007
UNION ALL
SELECT 'point_grant_waitings', id, user_id FROM point_grant_waitings WHERE user_id IN (910002, 910003)
UNION ALL
SELECT 'answer_analyses',    id, answer_id FROM answer_analyses  WHERE answer_id IN (@answer_a4, @answer_a5)
UNION ALL
SELECT 'audits',             id, auditable_id FROM audits WHERE auditable_id IN (@delivery_old, @delivery_recent) AND auditable_type = 'App\\Models\\Delivery';

-- ============================================================================
-- 期待結果まとめ（php artisan app:table-maintenance 実行後）
-- ----------------------------------------------------------------------------
-- 削除される想定:
--   delivered_users(user_id=900001), excluded_users(user_id=900001)
--   answers(user_id=910001, 910002, 910004), point_grant_waitings(answer_a2/status=granted)
--   answer_analyses(answer_a4/created_at=70日前)
--   audits(delivery_old / created_at=35日前)
--
-- 残る想定:
--   delivered_users(900002,900003), excluded_users(900002)
--   answers(910003, 910005, 910006, 910007)
--   point_grant_waitings(answer_a3/status=waiting)
--   answer_analyses(answer_a5/created_at=5日前)
--   audits(delivery_recent / created_at=10日前)
--   deliveries自体は3件ともすべて残る（deliveriesは削除対象テーブルではない）
-- ============================================================================
