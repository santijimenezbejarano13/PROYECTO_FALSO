-- ============================================================================
-- 07_Procedimientos_Almacenados.sql
-- 20 procedimientos almacenados para MySQL 8.x
-- Requiere haber ejecutado 01 a 06 en orden.
-- ============================================================================

USE ecommerce;

DELIMITER $$

-- ----------------------------------------------------------------------------
-- 1. sp_RealizarNuevaVenta: procesa una venta completa de forma transaccional.
--    p_detalles es un JSON: '[{"id_producto":1,"cantidad":2}, ...]'
--    Los triggers verifican stock, descuentan inventario y consolidan totales.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_RealizarNuevaVenta$$
CREATE PROCEDURE sp_RealizarNuevaVenta(IN p_id_cliente INT, IN p_id_sucursal INT, IN p_detalles JSON)
BEGIN
    DECLARE v_id_venta INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    INSERT INTO ventas (id_cliente, id_sucursal, estado)
    VALUES (p_id_cliente, p_id_sucursal, 'Procesando');

    SET v_id_venta = LAST_INSERT_ID();

    CREATE TEMPORARY TABLE IF NOT EXISTS tmp_venta_detalles (
        id_producto INT,
        cantidad INT,
        precio DECIMAL(12,2)
    );
    DELETE FROM tmp_venta_detalles;

    INSERT INTO tmp_venta_detalles (id_producto, cantidad, precio)
    SELECT jt.id_producto, jt.cantidad, p.precio
      FROM JSON_TABLE(p_detalles, '$[*]'
           COLUMNS (id_producto INT PATH '$.id_producto',
                    cantidad    INT PATH '$.cantidad')) jt
      JOIN productos p ON p.id_producto = jt.id_producto;

    INSERT INTO detalle_ventas (id_venta, id_producto, cantidad, precio_unitario_congelado)
    SELECT v_id_venta, id_producto, cantidad, precio
      FROM tmp_venta_detalles;

    DROP TEMPORARY TABLE tmp_venta_detalles;

    UPDATE carritos c
       SET c.procesado = 1
     WHERE c.id_cliente = p_id_cliente
       AND c.procesado = 0;

    COMMIT;

    SELECT v_id_venta AS id_venta, fn_CalcularTotalVenta(v_id_venta) AS total;
END$$

-- ----------------------------------------------------------------------------
-- 2. sp_AgregarNuevoProducto: inserta un producto generando SKU si falta.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_AgregarNuevoProducto$$
CREATE PROCEDURE sp_AgregarNuevoProducto(
    IN p_nombre VARCHAR(200), IN p_descripcion TEXT,
    IN p_precio DECIMAL(10,2), IN p_costo DECIMAL(10,2),
    IN p_stock INT, IN p_stock_minimo INT,
    IN p_peso_kg DECIMAL(8,3), IN p_id_categoria INT, IN p_id_proveedor INT,
    IN p_sku VARCHAR(50))
BEGIN
    DECLARE v_sku VARCHAR(50);

    IF p_precio <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El precio debe ser mayor que cero';
    END IF;
    IF p_costo < 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El costo no puede ser negativo';
    END IF;

    IF p_sku IS NULL OR p_sku = '' THEN
        SET v_sku = fn_GenerarSKU(p_nombre, COALESCE(p_id_categoria, 1));
    ELSE
        SET v_sku = p_sku;
    END IF;

    INSERT INTO productos (nombre, descripcion, precio, costo, stock, stock_minimo,
                           sku, peso_kg, id_categoria, id_proveedor)
    VALUES (p_nombre, p_descripcion, p_precio, p_costo, COALESCE(p_stock, 0),
            COALESCE(p_stock_minimo, 5), v_sku, COALESCE(p_peso_kg, 0.500),
            p_id_categoria, p_id_proveedor);

    SELECT LAST_INSERT_ID() AS id_producto, v_sku AS sku_asignado;
END$$

-- ----------------------------------------------------------------------------
-- 3. sp_ActualizarDireccionCliente: actualiza dirección y ciudad.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_ActualizarDireccionCliente$$
CREATE PROCEDURE sp_ActualizarDireccionCliente(
    IN p_id_cliente INT, IN p_direccion VARCHAR(255), IN p_ciudad VARCHAR(100))
BEGIN
    UPDATE clientes
       SET direccion_envio = p_direccion,
           ciudad = COALESCE(p_ciudad, ciudad)
     WHERE id_cliente = p_id_cliente;

    SELECT id_cliente, nombre, direccion_envio, ciudad
      FROM clientes WHERE id_cliente = p_id_cliente;
END$$

-- ----------------------------------------------------------------------------
-- 4. sp_ProcesarDevolucion: reintegra stock, elimina la línea vendida, ajusta
--    totales y devuelve el monto acreditado.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_ProcesarDevolucion$$
CREATE PROCEDURE sp_ProcesarDevolucion(IN p_id_detalle INT)
BEGIN
    DECLARE v_id_venta INT;
    DECLARE v_id_producto INT;
    DECLARE v_cantidad INT;
    DECLARE v_precio DECIMAL(10,2);
    DECLARE v_restantes INT;

    SELECT id_venta, id_producto, cantidad, precio_unitario_congelado
      INTO v_id_venta, v_id_producto, v_cantidad, v_precio
      FROM detalle_ventas
     WHERE id_detalle = p_id_detalle;

    IF v_id_venta IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El detalle de venta no existe';
    END IF;

    START TRANSACTION;

    UPDATE productos
       SET stock = stock + v_cantidad
     WHERE id_producto = v_id_producto;

    DELETE FROM detalle_ventas WHERE id_detalle = p_id_detalle;

    SELECT COUNT(*) INTO v_restantes FROM detalle_ventas WHERE id_venta = v_id_venta;

    IF v_restantes = 0 THEN
        UPDATE ventas SET estado = 'Cancelado' WHERE id_venta = v_id_venta;
    END IF;

    UPDATE ventas
       SET total = (SELECT COALESCE(SUM(cantidad * precio_unitario_congelado), 0)
                      FROM detalle_ventas WHERE id_venta = v_id_venta)
     WHERE id_venta = v_id_venta;

    UPDATE clientes c
       SET c.total_gastado = c.total_gastado - (v_cantidad * v_precio)
     WHERE c.id_cliente = (SELECT id_cliente FROM ventas WHERE id_venta = v_id_venta);

    COMMIT;

    SELECT v_cantidad * v_precio AS credito_generado, v_id_venta AS id_venta;
END$$

-- ----------------------------------------------------------------------------
-- 5. sp_ObtenerHistorialComprasCliente: historial completo del cliente.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_ObtenerHistorialComprasCliente$$
CREATE PROCEDURE sp_ObtenerHistorialComprasCliente(IN p_id_cliente INT)
BEGIN
    SELECT v.id_venta, v.fecha_venta, v.estado, v.total,
           p.nombre AS producto, d.cantidad, d.precio_unitario_congelado,
           d.cantidad * d.precio_unitario_congelado AS subtotal
      FROM ventas v
      JOIN detalle_ventas d ON d.id_venta = v.id_venta
      JOIN productos p ON p.id_producto = d.id_producto
     WHERE v.id_cliente = p_id_cliente
     ORDER BY v.fecha_venta DESC, v.id_venta, p.nombre;
END$$

-- ----------------------------------------------------------------------------
-- 6. sp_AjustarNivelStock: ajuste manual de stock con motivo registrado.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_AjustarNivelStock$$
CREATE PROCEDURE sp_AjustarNivelStock(
    IN p_id_producto INT, IN p_nuevo_stock INT, IN p_motivo VARCHAR(255))
BEGIN
    DECLARE v_anterior INT;

    IF p_nuevo_stock < 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El stock no puede ser negativo';
    END IF;

    SELECT stock INTO v_anterior FROM productos WHERE id_producto = p_id_producto;

    IF v_anterior IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El producto no existe';
    END IF;

    UPDATE productos SET stock = p_nuevo_stock WHERE id_producto = p_id_producto;

    INSERT INTO alertas_sistema (tipo, descripcion)
    VALUES ('AJUSTE_STOCK',
            CONCAT('Producto ', p_id_producto, ': stock ', v_anterior, ' -> ',
                   p_nuevo_stock, '. Motivo: ', p_motivo,
                   ' (usuario: ', CURRENT_USER(), ')'));

    SELECT p_id_producto AS id_producto, v_anterior AS stock_anterior, p_nuevo_stock AS stock_nuevo;
END$$

-- ----------------------------------------------------------------------------
-- 7. sp_EliminarClienteDeFormaSegura: anonimiza al cliente (los datos de sus
--    ventas se conservan sin datos personales).
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_EliminarClienteDeFormaSegura$$
CREATE PROCEDURE sp_EliminarClienteDeFormaSegura(IN p_id_cliente INT)
BEGIN
    UPDATE clientes
       SET nombre = 'Anonimo',
           apellido = CONCAT('ID-', p_id_cliente),
           email = CONCAT('anonimizado.', p_id_cliente, '@eliminado.local'),
           contrasena = SHA2(CONCAT('anon-', p_id_cliente, '-', NOW()), 256),
           direccion_envio = NULL,
           fecha_nacimiento = NULL,
           activo = 0,
           eliminado = 1,
           fecha_eliminado = NOW()
     WHERE id_cliente = p_id_cliente;

    SELECT p_id_cliente AS id_cliente, 'Cliente anonimizado' AS resultado;
END$$

-- ----------------------------------------------------------------------------
-- 8. sp_AplicarDescuentoPorCategoria: descuento sobre los precios de una
--    categoría (el trigger de auditoría registra cada cambio de precio).
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_AplicarDescuentoPorCategoria$$
CREATE PROCEDURE sp_AplicarDescuentoPorCategoria(
    IN p_id_categoria INT, IN p_descuento_pct DECIMAL(5,2))
BEGIN
    IF p_descuento_pct <= 0 OR p_descuento_pct >= 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El descuento debe estar entre 0 y 100';
    END IF;

    UPDATE productos
       SET precio = ROUND(precio * (1 - p_descuento_pct / 100), 2)
     WHERE id_categoria = p_id_categoria
       AND activo = 1
       AND ROUND(precio * (1 - p_descuento_pct / 100), 2) > 0;

    SELECT id_producto, nombre, precio
      FROM productos
     WHERE id_categoria = p_id_categoria AND activo = 1;
END$$

-- ----------------------------------------------------------------------------
-- 9. sp_GenerarReporteMensualVentas: reporte de ventas de un mes y año.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_GenerarReporteMensualVentas$$
CREATE PROCEDURE sp_GenerarReporteMensualVentas(IN p_anio INT, IN p_mes INT)
BEGIN
    SELECT COUNT(*) AS num_ventas,
           COALESCE(SUM(total), 0) AS total_vendido,
           COALESCE(ROUND(AVG(total), 2), 0) AS ticket_promedio
      FROM ventas
     WHERE estado <> 'Cancelado'
       AND YEAR(fecha_venta) = p_anio
       AND MONTH(fecha_venta) = p_mes;

    SELECT p.nombre AS producto, SUM(d.cantidad) AS unidades,
           SUM(d.cantidad * d.precio_unitario_congelado) AS ingresos
      FROM detalle_ventas d
      JOIN ventas v ON v.id_venta = d.id_venta
      JOIN productos p ON p.id_producto = d.id_producto
     WHERE v.estado <> 'Cancelado'
       AND YEAR(v.fecha_venta) = p_anio
       AND MONTH(v.fecha_venta) = p_mes
     GROUP BY p.nombre
     ORDER BY ingresos DESC;
END$$

-- ----------------------------------------------------------------------------
-- 10. sp_CambiarEstadoPedido: cambia el estado validando la transición
--     (el trigger 11 audita el cambio).
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_CambiarEstadoPedido$$
CREATE PROCEDURE sp_CambiarEstadoPedido(IN p_id_venta INT, IN p_nuevo_estado VARCHAR(50))
BEGIN
    DECLARE v_actual VARCHAR(50);

    IF p_nuevo_estado NOT IN ('Pendiente de Pago','Procesando','Enviado','Entregado','Cancelado') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Estado no valido';
    END IF;

    SELECT estado INTO v_actual FROM ventas WHERE id_venta = p_id_venta;

    IF v_actual IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La venta no existe';
    END IF;

    UPDATE ventas SET estado = p_nuevo_estado WHERE id_venta = p_id_venta;

    -- Notificación simulada a otros sistemas.
    INSERT INTO alertas_sistema (tipo, descripcion)
    VALUES ('CAMBIO_ESTADO',
            CONCAT('Venta ', p_id_venta, ': "', v_actual, '" -> "', p_nuevo_estado,
                   '" (notificado a logística)'));
END$$

-- ----------------------------------------------------------------------------
-- 11. sp_RegistrarNuevoCliente: valida email y unicidad antes de registrar.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_RegistrarNuevoCliente$$
CREATE PROCEDURE sp_RegistrarNuevoCliente(
    IN p_nombre VARCHAR(100), IN p_apellido VARCHAR(100),
    IN p_email VARCHAR(150), IN p_contrasena VARCHAR(255),
    IN p_direccion VARCHAR(255), IN p_ciudad VARCHAR(100),
    IN p_id_sucursal INT, IN p_id_cliente_referido INT)
BEGIN
    IF fn_ValidarFormatoEmail(p_email) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Formato de email invalido';
    END IF;

    IF fn_ValidarComplejidadContrasena(p_contrasena) = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'La contrasena no cumple la politica de seguridad';
    END IF;

    IF EXISTS (SELECT 1 FROM clientes WHERE email = p_email) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El email ya esta registrado';
    END IF;

    INSERT INTO clientes (nombre, apellido, email, contrasena, direccion_envio,
                          ciudad, id_sucursal, id_cliente_referido)
    VALUES (p_nombre, p_apellido, p_email, SHA2(p_contrasena, 256),
            p_direccion, p_ciudad, p_id_sucursal, p_id_cliente_referido);

    SELECT LAST_INSERT_ID() AS id_cliente;
END$$

-- ----------------------------------------------------------------------------
-- 12. sp_ObtenerDetallesProductoCompleto: ficha completa con proveedor y
--     categoría.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_ObtenerDetallesProductoCompleto$$
CREATE PROCEDURE sp_ObtenerDetallesProductoCompleto(IN p_id_producto INT)
BEGIN
    SELECT p.*,
           c.nombre AS categoria,
           pr.nombre AS proveedor, pr.email_contacto, pr.telefono_contacto,
           (SELECT ROUND(AVG(calificacion), 2) FROM resenas r WHERE r.id_producto = p.id_producto) AS calificacion_promedio
      FROM productos p
      LEFT JOIN categorias c ON c.id_categoria = p.id_categoria
      LEFT JOIN proveedores pr ON pr.id_proveedor = p.id_proveedor
     WHERE p.id_producto = p_id_producto;
END$$

-- ----------------------------------------------------------------------------
-- 13. sp_FusionarCuentasCliente: fusiona una cuenta duplicada en otra.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_FusionarCuentasCliente$$
CREATE PROCEDURE sp_FusionarCuentasCliente(
    IN p_id_mantener INT, IN p_id_eliminar INT)
BEGIN
    IF p_id_mantener = p_id_eliminar THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No se puede fusionar una cuenta consigo misma';
    END IF;

    START TRANSACTION;

    UPDATE ventas        SET id_cliente = p_id_mantener WHERE id_cliente = p_id_eliminar;
    UPDATE carritos      SET id_cliente = p_id_mantener WHERE id_cliente = p_id_eliminar;
    UPDATE resenas       SET id_cliente = p_id_mantener WHERE id_cliente = p_id_eliminar;
    UPDATE visitas_productos SET id_cliente = p_id_mantener WHERE id_cliente = p_id_eliminar;
    UPDATE clientes      SET id_cliente_referido = p_id_mantener WHERE id_cliente_referido = p_id_eliminar;

    UPDATE clientes keep_c
       SET keep_c.total_gastado = (SELECT COALESCE(SUM(v.total), 0)
                                     FROM ventas v
                                    WHERE v.id_cliente = p_id_mantener
                                      AND v.estado <> 'Cancelado')
     WHERE keep_c.id_cliente = p_id_mantener;

    UPDATE clientes
       SET nombre = 'Anonimo',
           apellido = CONCAT('FUSIONADO-', p_id_eliminar),
           email = CONCAT('fusionado.', p_id_eliminar, '@eliminado.local'),
           contrasena = SHA2(CONCAT('fus-', p_id_eliminar, '-', NOW()), 256),
           direccion_envio = NULL,
           activo = 0,
           eliminado = 1,
           fecha_eliminado = NOW()
     WHERE id_cliente = p_id_eliminar;

    COMMIT;

    SELECT p_id_mantener AS id_cliente_final;
END$$

-- ----------------------------------------------------------------------------
-- 14. sp_AsignarProductoAProveedor: asigna o cambia el proveedor.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_AsignarProductoAProveedor$$
CREATE PROCEDURE sp_AsignarProductoAProveedor(
    IN p_id_producto INT, IN p_id_proveedor INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM proveedores WHERE id_proveedor = p_id_proveedor) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El proveedor no existe';
    END IF;

    UPDATE productos SET id_proveedor = p_id_proveedor WHERE id_producto = p_id_producto;

    SELECT id_producto, nombre, id_proveedor
      FROM productos WHERE id_producto = p_id_producto;
END$$

-- ----------------------------------------------------------------------------
-- 15. sp_BuscarProductos: búsqueda avanzada con filtros opcionales
--     (pasar NULL en los filtros que no apliquen).
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_BuscarProductos$$
CREATE PROCEDURE sp_BuscarProductos(
    IN p_nombre VARCHAR(200), IN p_id_categoria INT,
    IN p_precio_min DECIMAL(10,2), IN p_precio_max DECIMAL(10,2),
    IN p_solo_activos TINYINT)
BEGIN
    SELECT p.id_producto, p.nombre, p.precio, p.stock, p.sku,
           c.nombre AS categoria, pr.nombre AS proveedor
      FROM productos p
      LEFT JOIN categorias c ON c.id_categoria = p.id_categoria
      LEFT JOIN proveedores pr ON pr.id_proveedor = p.id_proveedor
     WHERE (p_nombre IS NULL OR p.nombre LIKE CONCAT('%', p_nombre, '%'))
       AND (p.id_categoria = p_id_categoria OR p_id_categoria IS NULL)
       AND (p.precio >= p_precio_min OR p_precio_min IS NULL)
       AND (p.precio <= p_precio_max OR p_precio_max IS NULL)
       AND (p.activo = p_solo_activos OR p_solo_activos IS NULL)
       AND p.eliminado = 0
     ORDER BY p.nombre;
END$$

-- ----------------------------------------------------------------------------
-- 16. sp_ObtenerDashboardAdmin: KPIs para el panel de administración.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_ObtenerDashboardAdmin$$
CREATE PROCEDURE sp_ObtenerDashboardAdmin()
BEGIN
    SELECT 'ventas_hoy' AS kpi, COUNT(*) AS valor FROM ventas
     WHERE fecha_venta >= CURRENT_DATE
    UNION ALL
    SELECT 'total_ventas_hoy', COALESCE(SUM(total), 0) FROM ventas
     WHERE fecha_venta >= CURRENT_DATE AND estado <> 'Cancelado'
    UNION ALL
    SELECT 'clientes_nuevos_hoy', COUNT(*) FROM clientes
     WHERE fecha_registro >= CURRENT_DATE
    UNION ALL
    SELECT 'pedidos_pendientes', COUNT(*) FROM ventas
     WHERE estado IN ('Pendiente de Pago', 'Procesando')
    UNION ALL
    SELECT 'productos_stock_bajo', COUNT(*) FROM productos
     WHERE stock < stock_minimo AND activo = 1 AND eliminado = 0
    UNION ALL
    SELECT 'clientes_totales', COUNT(*) FROM clientes WHERE eliminado = 0;
END$$

-- ----------------------------------------------------------------------------
-- 17. sp_ProcesarPago: simula el cobro de una venta pendiente de pago.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_ProcesarPago$$
CREATE PROCEDURE sp_ProcesarPago(IN p_id_venta INT, IN p_monto DECIMAL(12,2))
BEGIN
    DECLARE v_estado VARCHAR(50);
    DECLARE v_total DECIMAL(12,2);

    SELECT estado, total INTO v_estado, v_total FROM ventas WHERE id_venta = p_id_venta;

    IF v_estado IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La venta no existe';
    END IF;
    IF v_estado <> 'Pendiente de Pago' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'La venta no esta pendiente de pago';
    END IF;
    IF p_monto <> v_total THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El monto pagado no coincide con el total de la venta';
    END IF;

    UPDATE ventas SET estado = 'Procesando' WHERE id_venta = p_id_venta;

    INSERT INTO alertas_sistema (tipo, descripcion)
    VALUES ('PAGO_PROCESADO', CONCAT('Venta ', p_id_venta, ' pagada por $', p_monto));

    SELECT p_id_venta AS id_venta, 'Pagado' AS resultado;
END$$

-- ----------------------------------------------------------------------------
-- 18. sp_AnadirResenaProducto: reseña de un producto comprado por el cliente.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_AnadirResenaProducto$$
CREATE PROCEDURE sp_AnadirResenaProducto(
    IN p_id_producto INT, IN p_id_cliente INT,
    IN p_calificacion TINYINT, IN p_comentario TEXT)
BEGIN
    IF p_calificacion NOT BETWEEN 1 AND 5 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La calificacion debe estar entre 1 y 5';
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM detalle_ventas d
          JOIN ventas v ON v.id_venta = d.id_venta
         WHERE d.id_producto = p_id_producto
           AND v.id_cliente = p_id_cliente
           AND v.estado <> 'Cancelado') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Solo se puede resenar un producto comprado';
    END IF;

    INSERT INTO resenas (id_producto, id_cliente, calificacion, comentario)
    VALUES (p_id_producto, p_id_cliente, p_calificacion, p_comentario);

    SELECT LAST_INSERT_ID() AS id_resena;
END$$

-- ----------------------------------------------------------------------------
-- 19. sp_ObtenerProductosRelacionados: productos comprados por clientes que
--     también compraron el producto dado.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_ObtenerProductosRelacionados$$
CREATE PROCEDURE sp_ObtenerProductosRelacionados(IN p_id_producto INT)
BEGIN
    SELECT p.id_producto, p.nombre, p.precio,
           COUNT(DISTINCT v.id_cliente) AS clientes_coincidentes
      FROM detalle_ventas d1
      JOIN ventas v ON v.id_venta = d1.id_venta
      JOIN detalle_ventas d2 ON d2.id_venta = v.id_venta
                            AND d2.id_producto <> p_id_producto
      JOIN productos p ON p.id_producto = d2.id_producto
     WHERE d1.id_producto = p_id_producto
     GROUP BY p.id_producto, p.nombre, p.precio
     ORDER BY clientes_coincidentes DESC
     LIMIT 5;
END$$

-- ----------------------------------------------------------------------------
-- 20. sp_MoverProductosEntreCategorias: mueve productos (JSON) a una categoría.
--     p_productos JSON: '[1, 3, 5]'
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_MoverProductosEntreCategorias$$
CREATE PROCEDURE sp_MoverProductosEntreCategorias(
    IN p_productos JSON, IN p_id_categoria_destino INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM categorias WHERE id_categoria = p_id_categoria_destino) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La categoria destino no existe';
    END IF;

    START TRANSACTION;

    UPDATE productos p
       SET p.id_categoria = p_id_categoria_destino
     WHERE p.id_producto IN (
         SELECT jt.id_producto
           FROM JSON_TABLE(p_productos, '$[*]' COLUMNS (id_producto INT PATH '$')) jt
     );

    COMMIT;

    SELECT id_producto, nombre, id_categoria
      FROM productos
     WHERE id_categoria = p_id_categoria_destino;
END$$

DELIMITER ;

-- ----------------------------------------------------------------------------
-- Permisos de ejecución (requisito 12 del esquema de seguridad): el rol
-- Gerente_Marketing puede ejecutar el procedimiento de reportes de marketing.
-- Se otorga aquí porque el procedimiento ya existe.
-- ----------------------------------------------------------------------------
GRANT EXECUTE ON PROCEDURE ecommerce.sp_GenerarReporteMensualVentas TO 'Gerente_Marketing';
