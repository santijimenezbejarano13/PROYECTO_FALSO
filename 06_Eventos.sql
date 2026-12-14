-- ============================================================================
-- 06_Eventos.sql
-- Tabla de reportes + 20 eventos programados para MySQL 8.x
-- Requiere haber ejecutado 01_Esquema_y_Datos.sql, 03_Funciones.sql y
-- 05_Triggers.sql. Ejecutar con un usuario con privilegio EVENT.
-- ============================================================================

USE ecommerce;

-- Tabla de reportes semanales (requerida por el evento 1).
CREATE TABLE IF NOT EXISTS reporte_ventas_semanales (
    id_reporte    INT AUTO_INCREMENT PRIMARY KEY,
    semana_inicio DATE NOT NULL,
    num_ventas    INT NOT NULL DEFAULT 0,
    total_vendido DECIMAL(12,2) NOT NULL DEFAULT 0,
    fecha_generacion DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY uq_semana (semana_inicio)
) ENGINE=InnoDB;

-- Activar el planificador de eventos (requiere privilegio SUPER).
SET GLOBAL event_scheduler = ON;

DELIMITER $$

-- ----------------------------------------------------------------------------
-- 1. evt_generate_weekly_sales_report: reporte de ventas de la semana pasada.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_generate_weekly_sales_report$$
CREATE EVENT evt_generate_weekly_sales_report
ON SCHEDULE EVERY 1 WEEK
STARTS (CURRENT_DATE + INTERVAL (6 - WEEKDAY(CURRENT_DATE)) DAY + INTERVAL 1 HOUR)
DO
BEGIN
    DELETE FROM reporte_ventas_semanales
     WHERE semana_inicio = CURRENT_DATE - INTERVAL (7 - WEEKDAY(CURRENT_DATE)) DAY;

    INSERT INTO reporte_ventas_semanales (semana_inicio, num_ventas, total_vendido)
    SELECT CURRENT_DATE - INTERVAL (7 - WEEKDAY(CURRENT_DATE)) DAY,
           COUNT(*),
           COALESCE(SUM(total), 0)
      FROM ventas
     WHERE estado <> 'Cancelado'
       AND fecha_venta >= CURRENT_DATE - INTERVAL (7 - WEEKDAY(CURRENT_DATE)) DAY
       AND fecha_venta <  CURRENT_DATE - INTERVAL WEEKDAY(CURRENT_DATE) DAY;
END$$

-- ----------------------------------------------------------------------------
-- 2. evt_cleanup_temp_tables_daily: limpia tablas temporales con más de 7 días.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_cleanup_temp_tables_daily$$
CREATE EVENT evt_cleanup_temp_tables_daily
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 2 HOUR)
DO
    DELETE FROM tabla_temporal_limpieza
     WHERE fecha < NOW() - INTERVAL 7 DAY$$

-- ----------------------------------------------------------------------------
-- 3. evt_archive_old_logs_monthly: archiva logs con más de 6 meses.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_archive_old_logs_monthly$$
CREATE EVENT evt_archive_old_logs_monthly
ON SCHEDULE EVERY 1 MONTH
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 3 HOUR)
DO
BEGIN
    INSERT INTO logs_antiguos (contenido, fecha_log)
    SELECT CONCAT('log_cambios_precio|', id_log, '|producto=', id_producto,
                  '|antes=', precio_anterior, '|nuevo=', precio_nuevo),
           fecha_cambio
      FROM log_cambios_precio
     WHERE fecha_cambio < NOW() - INTERVAL 6 MONTH;

    DELETE FROM log_cambios_precio
     WHERE fecha_cambio < NOW() - INTERVAL 6 MONTH;

    DELETE FROM auditoria_clientes
     WHERE fecha_evento < NOW() - INTERVAL 6 MONTH;
END$$

-- ----------------------------------------------------------------------------
-- 4. evt_deactivate_expired_promotions_hourly: desactiva promociones vencidas.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_deactivate_expired_promotions_hourly$$
CREATE EVENT evt_deactivate_expired_promotions_hourly
ON SCHEDULE EVERY 1 HOUR
DO
    UPDATE promociones
       SET activa = 0
     WHERE activa = 1
       AND fecha_fin < NOW()$$

-- ----------------------------------------------------------------------------
-- 5. evt_recalculate_customer_loyalty_tiers_nightly: recalcula el nivel de
--    lealtad según el gasto total.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_recalculate_customer_loyalty_tiers_nightly$$
CREATE EVENT evt_recalculate_customer_loyalty_tiers_nightly
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 4 HOUR)
DO
    UPDATE clientes
       SET nivel_lealtad = CASE
            WHEN total_gastado >= 20000 THEN 'Oro'
            WHEN total_gastado >= 5000  THEN 'Plata'
            ELSE 'Bronce'
           END
     WHERE eliminado = 0$$

-- ----------------------------------------------------------------------------
-- 6. evt_generate_reorder_list_daily: lista de productos a reabastecer.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_generate_reorder_list_daily$$
CREATE EVENT evt_generate_reorder_list_daily
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 5 HOUR)
DO
BEGIN
    DELETE FROM lista_reabastecimiento
     WHERE fecha_generacion < CURRENT_DATE;

    INSERT INTO lista_reabastecimiento (id_producto, stock_actual, stock_minimo, cantidad_sugerida)
    SELECT id_producto, stock, stock_minimo,
           GREATEST(stock_minimo * 2 - stock, stock_minimo - stock)
      FROM productos
     WHERE activo = 1 AND eliminado = 0 AND stock < stock_minimo;
END$$

-- ----------------------------------------------------------------------------
-- 7. evt_rebuild_indexes_weekly: OPTIMIZE TABLE sobre las tablas más usadas.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_rebuild_indexes_weekly$$
CREATE EVENT evt_rebuild_indexes_weekly
ON SCHEDULE EVERY 1 WEEK
STARTS (CURRENT_DATE + INTERVAL (7 - WEEKDAY(CURRENT_DATE)) DAY + INTERVAL 3 HOUR)
DO
    OPTIMIZE TABLE ventas, detalle_ventas, productos, clientes$$

-- ----------------------------------------------------------------------------
-- 8. evt_suspend_inactive_accounts_quarterly: desactiva cuentas sin actividad
--    (registro o compra) en más de un año.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_suspend_inactive_accounts_quarterly$$
CREATE EVENT evt_suspend_inactive_accounts_quarterly
ON SCHEDULE EVERY 3 MONTH
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 6 HOUR)
DO
    UPDATE clientes
       SET activo = 0
     WHERE activo = 1
       AND eliminado = 0
       AND COALESCE(fecha_ultimo_pedido, fecha_registro) < NOW() - INTERVAL 1 YEAR$$

-- ----------------------------------------------------------------------------
-- 9. evt_aggregate_daily_sales_data: resumen de ventas del día anterior.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_aggregate_daily_sales_data$$
CREATE EVENT evt_aggregate_daily_sales_data
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 1 HOUR)
DO
BEGIN
    DELETE FROM resumen_ventas_diarias
     WHERE fecha_resumen = CURRENT_DATE - INTERVAL 1 DAY;

    INSERT INTO resumen_ventas_diarias (fecha_resumen, num_ventas, total_vendido)
    SELECT CURRENT_DATE - INTERVAL 1 DAY,
           COUNT(*),
           COALESCE(SUM(total), 0)
      FROM ventas
     WHERE estado <> 'Cancelado'
       AND fecha_venta >= CURRENT_DATE - INTERVAL 1 DAY
       AND fecha_venta <  CURRENT_DATE;
END$$

-- ----------------------------------------------------------------------------
-- 10. evt_check_data_consistency_nightly: busca inconsistencias (ventas sin
--     detalles, ventas con total divergente).
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_check_data_consistency_nightly$$
CREATE EVENT evt_check_data_consistency_nightly
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 0 HOUR)
DO
BEGIN
    INSERT INTO alertas_sistema (tipo, descripcion)
    SELECT 'INCONSISTENCIA',
           CONCAT('Venta ', v.id_venta, ' no tiene detalles')
      FROM ventas v
      LEFT JOIN detalle_ventas d ON d.id_venta = v.id_venta
     WHERE d.id_detalle IS NULL
       AND v.fecha_venta < NOW() - INTERVAL 1 DAY;

    INSERT INTO alertas_sistema (tipo, descripcion)
    SELECT 'INCONSISTENCIA',
           CONCAT('Venta ', v.id_venta, ' total divergente: registrado=', v.total,
                  ' calculado=', COALESCE(SUM(d.cantidad * d.precio_unitario_congelado), 0))
      FROM ventas v
      JOIN detalle_ventas d ON d.id_venta = v.id_venta
     GROUP BY v.id_venta, v.total
    HAVING v.total <> COALESCE(SUM(d.cantidad * d.precio_unitario_congelado), 0);
END$$

-- ----------------------------------------------------------------------------
-- 11. evt_send_birthday_greetings_daily: lista de cumpleaños del día para
--     enviar cupones.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_send_birthday_greetings_daily$$
CREATE EVENT evt_send_birthday_greetings_daily
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 8 HOUR)
DO
    INSERT INTO alertas_sistema (tipo, descripcion)
    SELECT 'CUMPLEANOS',
           CONCAT('Enviar cupon a ', nombre, ' ', apellido, ' (', email, ')')
      FROM clientes
     WHERE activo = 1 AND eliminado = 0
       AND MONTH(fecha_nacimiento) = MONTH(CURRENT_DATE)
       AND DAY(fecha_nacimiento) = DAY(CURRENT_DATE)$$

-- ----------------------------------------------------------------------------
-- 12. evt_update_product_rankings_hourly: ranking de productos populares.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_update_product_rankings_hourly$$
CREATE EVENT evt_update_product_rankings_hourly
ON SCHEDULE EVERY 1 HOUR
DO
BEGIN
    DELETE FROM productos_ranking
     WHERE fecha_calculo < NOW() - INTERVAL 7 DAY;

    INSERT INTO productos_ranking (posicion, id_producto, nombre, unidades_vendidas, ingresos)
    SELECT ROW_NUMBER() OVER (ORDER BY SUM(d.cantidad * d.precio_unitario_congelado) DESC),
           p.id_producto, p.nombre,
           COALESCE(SUM(d.cantidad), 0),
           COALESCE(SUM(d.cantidad * d.precio_unitario_congelado), 0)
      FROM productos p
      LEFT JOIN detalle_ventas d ON d.id_producto = p.id_producto
     GROUP BY p.id_producto, p.nombre
     ORDER BY SUM(d.cantidad * d.precio_unitario_congelado) DESC
     LIMIT 10;
END$$

-- ----------------------------------------------------------------------------
-- 13. evt_backup_critical_tables_daily: respaldo lógico de tablas críticas
--     (copias de seguridad dentro de la BD; para dump físico usar mysqldump).
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_backup_critical_tables_daily$$
CREATE EVENT evt_backup_critical_tables_daily
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 23 HOUR)
DO
BEGIN
    CREATE TABLE IF NOT EXISTS backup_clientes LIKE clientes;
    CREATE TABLE IF NOT EXISTS backup_productos LIKE productos;
    CREATE TABLE IF NOT EXISTS backup_ventas LIKE ventas;

    DELETE FROM backup_clientes;
    DELETE FROM backup_productos;
    DELETE FROM backup_ventas;

    INSERT INTO backup_clientes   SELECT * FROM clientes;
    INSERT INTO backup_productos  SELECT * FROM productos;
    INSERT INTO backup_ventas     SELECT * FROM ventas;
END$$

-- ----------------------------------------------------------------------------
-- 14. evt_clear_abandoned_carts_daily: borra carritos abandonados hace más de
--     72 horas.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_clear_abandoned_carts_daily$$
CREATE EVENT evt_clear_abandoned_carts_daily
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 7 HOUR)
DO
    DELETE FROM carritos
     WHERE procesado = 0
       AND fecha_agregado < NOW() - INTERVAL 72 HOUR$$

-- ----------------------------------------------------------------------------
-- 15. evt_calculate_monthly_kpis: KPIs del mes anterior.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_calculate_monthly_kpis$$
CREATE EVENT evt_calculate_monthly_kpis
ON SCHEDULE EVERY 1 MONTH
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 9 HOUR)
DO
BEGIN
    DELETE FROM kpis_mensuales
     WHERE anio = YEAR(CURRENT_DATE - INTERVAL 1 MONTH)
       AND mes = MONTH(CURRENT_DATE - INTERVAL 1 MONTH);

    INSERT INTO kpis_mensuales (anio, mes, num_ventas, total_vendido, ticket_promedio)
    SELECT YEAR(fecha_venta), MONTH(fecha_venta), COUNT(*),
           COALESCE(SUM(total), 0),
           COALESCE(ROUND(AVG(total), 2), 0)
      FROM ventas
     WHERE estado <> 'Cancelado'
       AND fecha_venta >= CURRENT_DATE - INTERVAL 1 MONTH
       AND fecha_venta <  CURRENT_DATE - INTERVAL (DAY(CURRENT_DATE) - 1) DAY
     GROUP BY YEAR(fecha_venta), MONTH(fecha_venta);

    UPDATE kpis_mensuales k
       SET nuevos_clientes = (
           SELECT COUNT(*) FROM clientes c
            WHERE YEAR(c.fecha_registro) = k.anio
              AND MONTH(c.fecha_registro) = k.mes
       )
     WHERE anio = YEAR(CURRENT_DATE - INTERVAL 1 MONTH)
       AND mes = MONTH(CURRENT_DATE - INTERVAL 1 MONTH);
END$$

-- ----------------------------------------------------------------------------
-- 16. evt_refresh_materialized_views_nightly: refresca las "vistas
--     materializadas" emuladas con tablas (resumen y ranking).
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_refresh_materialized_views_nightly$$
CREATE EVENT evt_refresh_materialized_views_nightly
ON SCHEDULE EVERY 1 DAY
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 10 HOUR)
DO
BEGIN
    DELETE FROM resumen_ventas_diarias
     WHERE fecha_resumen >= CURRENT_DATE - INTERVAL 30 DAY;

    INSERT INTO resumen_ventas_diarias (fecha_resumen, num_ventas, total_vendido)
    SELECT DATE(fecha_venta), COUNT(*), COALESCE(SUM(total), 0)
      FROM ventas
     WHERE estado <> 'Cancelado'
       AND fecha_venta >= CURRENT_DATE - INTERVAL 30 DAY
     GROUP BY DATE(fecha_venta);
END$$

-- ----------------------------------------------------------------------------
-- 17. evt_log_database_size_weekly: registra el tamaño de la base de datos.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_log_database_size_weekly$$
CREATE EVENT evt_log_database_size_weekly
ON SCHEDULE EVERY 1 WEEK
STARTS (CURRENT_DATE + INTERVAL (7 - WEEKDAY(CURRENT_DATE)) DAY + INTERVAL 6 HOUR)
DO
    INSERT INTO log_tamano_bd (tamano_mb)
    SELECT ROUND(SUM(data_length + index_length) / 1024 / 1024, 2)
      FROM information_schema.tables
     WHERE table_schema = 'ecommerce'$$

-- ----------------------------------------------------------------------------
-- 18. evt_detect_fraudulent_activity_hourly: detecta actividad sospechosa
--     (múltiples ventas canceladas del mismo cliente en 24 horas).
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_detect_fraudulent_activity_hourly$$
CREATE EVENT evt_detect_fraudulent_activity_hourly
ON SCHEDULE EVERY 1 HOUR
DO
    INSERT INTO alertas_sistema (tipo, descripcion)
    SELECT 'FRAUDE',
           CONCAT('Cliente ', c.id_cliente, ' (', c.email, ') con ',
                  COUNT(*), ' pedidos cancelados en 24h')
      FROM ventas v
      JOIN clientes c ON c.id_cliente = v.id_cliente
     WHERE v.estado = 'Cancelado'
       AND v.fecha_venta >= NOW() - INTERVAL 24 HOUR
     GROUP BY c.id_cliente, c.email
    HAVING COUNT(*) >= 3$$

-- ----------------------------------------------------------------------------
-- 19. evt_generate_supplier_performance_report_monthly: rendimiento de
--     proveedores del mes anterior.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_generate_supplier_performance_report_monthly$$
CREATE EVENT evt_generate_supplier_performance_report_monthly
ON SCHEDULE EVERY 1 MONTH
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 11 HOUR)
DO
    INSERT INTO alertas_sistema (tipo, descripcion)
    SELECT 'REPORTE_PROVEEDORES',
           CONCAT(pr.nombre, ': ', COALESCE(SUM(d.cantidad), 0), ' unidades, $',
                  COALESCE(SUM(d.cantidad * d.precio_unitario_congelado), 0), ' del mes')
      FROM proveedores pr
      LEFT JOIN productos p ON p.id_proveedor = pr.id_proveedor
      LEFT JOIN detalle_ventas d ON d.id_producto = p.id_producto
      LEFT JOIN ventas v ON v.id_venta = d.id_venta
        AND v.estado <> 'Cancelado'
        AND v.fecha_venta >= CURRENT_DATE - INTERVAL 1 MONTH
        AND v.fecha_venta <  CURRENT_DATE - INTERVAL DAY(CURRENT_DATE) - 1 DAY
     GROUP BY pr.nombre
     ORDER BY COALESCE(SUM(d.cantidad * d.precio_unitario_congelado), 0) DESC$$

-- ----------------------------------------------------------------------------
-- 20. evt_purge_soft_deleted_records_weekly: borra definitivamente registros
--     marcados como eliminados hace más de 30 días (sin ventas asociadas).
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_purge_soft_deleted_records_weekly$$
CREATE EVENT evt_purge_soft_deleted_records_weekly
ON SCHEDULE EVERY 1 WEEK
STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 12 HOUR)
DO
BEGIN
    DELETE FROM productos
     WHERE eliminado = 1
       AND fecha_eliminado < NOW() - INTERVAL 30 DAY
       AND NOT EXISTS (SELECT 1 FROM detalle_ventas d WHERE d.id_producto = productos.id_producto);

    DELETE FROM clientes
     WHERE eliminado = 1
       AND fecha_eliminado < NOW() - INTERVAL 30 DAY
       AND NOT EXISTS (SELECT 1 FROM ventas v WHERE v.id_cliente = clientes.id_cliente);
END$$

-- ----------------------------------------------------------------------------
-- Soporte del trigger 18 (auditoría de permisos): ejecuta la detección de
-- cambios en los privilegios cada hora.
-- ----------------------------------------------------------------------------
DROP EVENT IF EXISTS evt_audit_permission_changes_hourly$$
CREATE EVENT evt_audit_permission_changes_hourly
ON SCHEDULE EVERY 1 HOUR
DO
    CALL sp_auditar_permisos()$$

DELIMITER ;

SHOW EVENTS FROM ecommerce;
