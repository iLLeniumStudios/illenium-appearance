-- ESX only, when esx_skin is replaced by illenium-appearance: the appearance is stored in users.skin (same column as esx_skin.sql)
-- MariaDB. On MySQL use: ALTER TABLE `users` ADD COLUMN `skin` LONGTEXT NULL DEFAULT NULL;
ALTER TABLE `users` ADD COLUMN IF NOT EXISTS `skin` LONGTEXT NULL DEFAULT NULL;
