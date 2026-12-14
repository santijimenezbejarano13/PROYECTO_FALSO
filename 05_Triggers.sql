-- ============================================================================
-- 05_Triggers.sql
-- Tabla de auditoría de precios + 20 triggers para MySQL 8.x
-- Requiere haber ejecutado 01_Esquema_y_Datos.sql
-- ============================================================================

USE ecommerce;

-- Tabla de auditoría de cambios de precio (requerida por el trigger 1).
CREATE TABLE IF NOT EXISTS log_cambios_precio (
    id_log        INT AUTO_INCREMENT PRIMARY KEY,
    id_producto   INT NOT NULL,
    precio_anterior DECIMAL(10,2),
    precio_nuevo    DECIMAL(10,2),
    usuario         VARCHAR(100),
    fecha_cambio    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

DELIMITER $$

-- ----------------------------------------------------------------------------
-- 1. trg_audit_precio_producto_after_update: registra cada cambio de precio.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_audit_precio_producto_after_update$$
CREATE TRIGGER trg_audit_precio_producto_after_update
AFTER UPDATE ON productos
FOR EACH ROW
BEGIN
    IF OLD.precio <> NEW.precio THEN
        INSERT INTO log_cambios_precio (id_producto, precio_anterior, precio_nuevo, usuario)
        VALUES (NEW.id_producto, OLD.precio, NEW.precio, CURRENT_USER());
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 2. trg_check_stock_before_insert_venta: verifica stock antes de registrar
--    una línea de venta; aborta si no hay existencias suficientes.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_check_stock_before_insert_venta$$
CREATE TRIGGER trg_check_stock_before_insert_venta
BEFORE INSERT ON detalle_ventas
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;
    SELECT stock INTO v_stock FROM productos WHERE id_producto = NEW.id_producto;
    IF v_stock IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El producto no existe';
    END IF;
    IF v_stock < NEW.cantidad THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Stock insuficiente para registrar la venta';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 3. trg_update_stock_after_insert_venta: descuenta el stock y consolida el
--    total de la venta y el gasto del cliente tras cada línea vendida.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_update_stock_after_insert_venta$$
CREATE TRIGGER trg_update_stock_after_insert_venta
AFTER INSERT ON detalle_ventas
FOR EACH ROW
BEGIN
    UPDATE productos
       SET stock = stock - NEW.cantidad
     WHERE id_producto = NEW.id_producto;

    UPDATE ventas
       SET total = total + (NEW.cantidad * NEW.precio_unitario_congelado)
     WHERE id_venta = NEW.id_venta;

    UPDATE clientes
       SET total_gastado = total_gastado + (NEW.cantidad * NEW.precio_unitario_congelado)
     WHERE id_cliente = (SELECT id_cliente FROM ventas WHERE id_venta = NEW.id_venta);
END$$

-- ----------------------------------------------------------------------------
-- 4. trg_prevent_delete_categoria_with_products: impide borrar categorías con
--    productos asociados.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_prevent_delete_categoria_with_products$$
CREATE TRIGGER trg_prevent_delete_categoria_with_products
BEFORE DELETE ON categorias
FOR EACH ROW
BEGIN
    DECLARE v_count INT;
    SELECT COUNT(*) INTO v_count FROM productos WHERE id_categoria = OLD.id_categoria;
    IF v_count > 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'No se puede eliminar una categoria con productos asociados';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 5. trg_log_new_customer_after_insert: audita cada cliente nuevo.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_log_new_customer_after_insert$$
CREATE TRIGGER trg_log_new_customer_after_insert
AFTER INSERT ON clientes
FOR EACH ROW
BEGIN
    INSERT INTO auditoria_clientes (id_cliente, nombre, email, accion)
    VALUES (NEW.id_cliente, CONCAT(NEW.nombre, ' ', NEW.apellido), NEW.email, 'INSERT');
END$$

-- ----------------------------------------------------------------------------
-- 6. trg_update_total_gastado_cliente: mantiene total_gastado del cliente
--    cuando se modifica (corrige) una línea de venta existente.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_update_total_gastado_cliente$$
CREATE TRIGGER trg_update_total_gastado_cliente
AFTER UPDATE ON detalle_ventas
FOR EACH ROW
BEGIN
    UPDATE clientes
       SET total_gastado = total_gastado
                            + (NEW.cantidad * NEW.precio_unitario_congelado)
                            - (OLD.cantidad * OLD.precio_unitario_congelado)
     WHERE id_cliente = (SELECT id_cliente FROM ventas WHERE id_venta = NEW.id_venta);
END$$

-- ----------------------------------------------------------------------------
-- 7. trg_set_fecha_modificacion_producto: sella la fecha de última
--    modificación del producto.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_set_fecha_modificacion_producto$$
CREATE TRIGGER trg_set_fecha_modificacion_producto
BEFORE UPDATE ON productos
FOR EACH ROW
BEGIN
    SET NEW.fecha_modificacion = NOW();
END$$

-- ----------------------------------------------------------------------------
-- 8. trg_prevent_negative_stock: impide actualizar el stock a un valor
--    negativo.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_prevent_negative_stock$$
CREATE TRIGGER trg_prevent_negative_stock
BEFORE UPDATE ON productos
FOR EACH ROW
BEGIN
    IF NEW.stock < 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El stock no puede ser negativo';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 9. trg_capitalize_nombre_cliente: capitaliza nombre y apellido al insertar.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_capitalize_nombre_cliente$$
CREATE TRIGGER trg_capitalize_nombre_cliente
BEFORE INSERT ON clientes
FOR EACH ROW
BEGIN
    SET NEW.nombre   = CONCAT(UPPER(LEFT(NEW.nombre, 1)), SUBSTRING(NEW.nombre, 2));
    SET NEW.apellido = CONCAT(UPPER(LEFT(NEW.apellido, 1)), SUBSTRING(NEW.apellido, 2));
END$$

-- ----------------------------------------------------------------------------
-- 10. trg_recalculate_total_venta_on_detalle_change: recalcula el total de la
--     venta cuando se modifica una línea (cambio de producto en el detalle).
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_recalculate_total_venta_on_detalle_change$$
CREATE TRIGGER trg_recalculate_total_venta_on_detalle_change
AFTER UPDATE ON detalle_ventas
FOR EACH ROW
BEGIN
    IF OLD.id_producto <> NEW.id_producto THEN
        UPDATE ventas
           SET total = (SELECT COALESCE(SUM(cantidad * precio_unitario_congelado), 0)
                          FROM detalle_ventas WHERE id_venta = NEW.id_venta)
         WHERE id_venta = NEW.id_venta;
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 11. trg_log_order_status_change: audita cada cambio de estado de un pedido.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_log_order_status_change$$
CREATE TRIGGER trg_log_order_status_change
AFTER UPDATE ON ventas
FOR EACH ROW
BEGIN
    IF OLD.estado <> NEW.estado THEN
        INSERT INTO log_cambios_estado (id_venta, estado_anterior, estado_nuevo)
        VALUES (NEW.id_venta, OLD.estado, NEW.estado);
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 12. trg_prevent_price_zero_or_less: impide precios en cero o negativos al
--     actualizar (la restricción CHECK de la tabla cubre los INSERT).
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_prevent_price_zero_or_less$$
CREATE TRIGGER trg_prevent_price_zero_or_less
BEFORE UPDATE ON productos
FOR EACH ROW
BEGIN
    IF NEW.precio <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El precio debe ser mayor que cero';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 13. trg_send_stock_alert_on_low_stock: alerta cuando el stock cruza hacia
--     abajo el umbral mínimo.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_send_stock_alert_on_low_stock$$
CREATE TRIGGER trg_send_stock_alert_on_low_stock
AFTER UPDATE ON productos
FOR EACH ROW
BEGIN
    IF NEW.stock < NEW.stock_minimo AND OLD.stock >= OLD.stock_minimo THEN
        INSERT INTO alertas_stock (id_producto, stock_actual, mensaje)
        VALUES (NEW.id_producto, NEW.stock,
                CONCAT('Stock bajo: ', NEW.nombre, ' tiene ', NEW.stock, ' unidades'));
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 14. trg_archive_deleted_venta: archiva la venta (y sus líneas) antes de
--     borrarla.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_archive_deleted_venta$$
CREATE TRIGGER trg_archive_deleted_venta
BEFORE DELETE ON ventas
FOR EACH ROW
BEGIN
    INSERT INTO archivo_ventas (id_venta, id_cliente, fecha_venta, estado, total)
    VALUES (OLD.id_venta, OLD.id_cliente, OLD.fecha_venta, OLD.estado, OLD.total);

    INSERT INTO archivo_detalle_ventas (id_detalle, id_venta, id_producto, cantidad, precio_unitario_congelado)
    SELECT id_detalle, id_venta, id_producto, cantidad, precio_unitario_congelado
      FROM detalle_ventas
     WHERE id_venta = OLD.id_venta;
END$$

-- ----------------------------------------------------------------------------
-- 15. trg_validate_email_format_on_customer: valida el formato del email al
--     insertar (complemento al actualizar, más abajo).
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_validate_email_format_on_customer$$
CREATE TRIGGER trg_validate_email_format_on_customer
BEFORE INSERT ON clientes
FOR EACH ROW
BEGIN
    IF NEW.email NOT REGEXP '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Formato de email invalido';
    END IF;
END$$

DROP TRIGGER IF EXISTS trg_validate_email_format_on_customer_upd$$
CREATE TRIGGER trg_validate_email_format_on_customer_upd
BEFORE UPDATE ON clientes
FOR EACH ROW
BEGIN
    IF NEW.email NOT REGEXP '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Formato de email invalido';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 16. trg_update_last_order_date_customer: sella la fecha del último pedido
--     del cliente.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_update_last_order_date_customer$$
CREATE TRIGGER trg_update_last_order_date_customer
AFTER INSERT ON ventas
FOR EACH ROW
BEGIN
    UPDATE clientes
       SET fecha_ultimo_pedido = NEW.fecha_venta
     WHERE id_cliente = NEW.id_cliente;
END$$

-- ----------------------------------------------------------------------------
-- 17. trg_prevent_self_referral: impide que un cliente se referencie a sí
--     mismo en el programa de referidos.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_prevent_self_referral$$
CREATE TRIGGER trg_prevent_self_referral
BEFORE INSERT ON clientes
FOR EACH ROW
BEGIN
    IF NEW.id_cliente_referido IS NOT NULL AND NEW.id_cliente_referido = NEW.id_cliente THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Un cliente no puede referirse a si mismo';
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 18. trg_log_permission_changes: MySQL no dispara triggers sobre GRANT/REVOKE.
--     La auditoría de permisos se implementa comparando el checksum de las
--     tablas mysql.tables_priv / mysql.db contra el último registrado
--     (tabla logs_permisos). La rutina sp_auditar_permisos hace la detección
--     y el evento evt_audit_permission_changes_hourly (06_Eventos.sql) la
--     ejecuta cada hora.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_auditar_permisos$$
CREATE PROCEDURE sp_auditar_permisos()
BEGIN
    DECLARE v_actual CHAR(64);
    DECLARE v_anterior CHAR(64);

    SELECT COALESCE(MAX(checksum_nuevo), '') INTO v_anterior FROM logs_permisos;

    SELECT COALESCE(SUM(CRC32(CONCAT_WS('|', Host, User, Db, Table_name, Table_priv))), 0)
      INTO v_actual
      FROM mysql.tables_priv
     WHERE Db = 'ecommerce';

    IF v_actual <> v_anterior THEN
        INSERT INTO logs_permisos (checksum_anterior, checksum_nuevo)
        VALUES (NULLIF(v_anterior, ''), v_actual);
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 19. trg_assign_default_category_on_null: asigna la categoría "General" a
--     productos insertados sin categoría.
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_assign_default_category_on_null$$
CREATE TRIGGER trg_assign_default_category_on_null
BEFORE INSERT ON productos
FOR EACH ROW
BEGIN
    IF NEW.id_categoria IS NULL THEN
        SET NEW.id_categoria = (SELECT id_categoria FROM categorias WHERE nombre = 'General');
    END IF;
END$$

-- ----------------------------------------------------------------------------
-- 20. trg_update_producto_count_in_categoria: mantiene el contador de
--     productos por categoría (insertar, mover y eliminar).
-- ----------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_update_producto_count_in_categoria$$
CREATE TRIGGER trg_update_producto_count_in_categoria
AFTER INSERT ON productos
FOR EACH ROW
BEGIN
    UPDATE categorias
       SET num_productos = num_productos + 1
     WHERE id_categoria = NEW.id_categoria;
END$$

DROP TRIGGER IF EXISTS trg_update_producto_count_on_delete$$
CREATE TRIGGER trg_update_producto_count_on_delete
AFTER DELETE ON productos
FOR EACH ROW
BEGIN
    UPDATE categorias
       SET num_productos = GREATEST(num_productos - 1, 0)
     WHERE id_categoria = OLD.id_categoria;
END$$

DROP TRIGGER IF EXISTS trg_update_producto_count_on_move$$
CREATE TRIGGER trg_update_producto_count_on_move
AFTER UPDATE ON productos
FOR EACH ROW
BEGIN
    IF OLD.id_categoria <> NEW.id_categoria THEN
        UPDATE categorias
           SET num_productos = GREATEST(num_productos - 1, 0)
         WHERE id_categoria = OLD.id_categoria;
        UPDATE categorias
           SET num_productos = num_productos + 1
         WHERE id_categoria = NEW.id_categoria;
    END IF;
END$$

DELIMITER ;
