-- ============================================================================
-- 03_Funciones.sql
-- 20 funciones definidas por el usuario (UDFs) para MySQL 8.x
-- Requiere haber ejecutado 01_Esquema_y_Datos.sql
-- Nota: log_timestamps y binlog pueden requerir log_bin_trust_function_creators
-- ============================================================================

USE ecommerce;
SET GLOBAL log_bin_trust_function_creators = 1;

DELIMITER $$

-- 1. fn_CalcularTotalVenta: monto total de una venta específica.
DROP FUNCTION IF EXISTS fn_CalcularTotalVenta$$
CREATE FUNCTION fn_CalcularTotalVenta(p_id_venta INT)
RETURNS DECIMAL(12,2)
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(12,2);
    SELECT COALESCE(SUM(cantidad * precio_unitario_congelado), 0)
      INTO v_total
      FROM detalle_ventas
     WHERE id_venta = p_id_venta;
    RETURN v_total;
END$$

-- 2. fn_VerificarDisponibilidadStock: 1 si hay stock suficiente, 0 si no.
DROP FUNCTION IF EXISTS fn_VerificarDisponibilidadStock$$
CREATE FUNCTION fn_VerificarDisponibilidadStock(p_id_producto INT, p_cantidad INT)
RETURNS TINYINT
READS SQL DATA
BEGIN
    DECLARE v_stock INT;
    SELECT stock INTO v_stock FROM productos WHERE id_producto = p_id_producto;
    IF v_stock IS NULL OR v_stock < p_cantidad THEN
        RETURN 0;
    END IF;
    RETURN 1;
END$$

-- 3. fn_ObtenerPrecioProducto: precio de venta actual de un producto.
DROP FUNCTION IF EXISTS fn_ObtenerPrecioProducto$$
CREATE FUNCTION fn_ObtenerPrecioProducto(p_id_producto INT)
RETURNS DECIMAL(10,2)
READS SQL DATA
BEGIN
    DECLARE v_precio DECIMAL(10,2);
    SELECT precio INTO v_precio FROM productos WHERE id_producto = p_id_producto;
    RETURN v_precio;
END$$

-- 4. fn_CalcularEdadCliente: edad en años a partir de la fecha de nacimiento.
DROP FUNCTION IF EXISTS fn_CalcularEdadCliente$$
CREATE FUNCTION fn_CalcularEdadCliente(p_id_cliente INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_nac DATE;
    SELECT fecha_nacimiento INTO v_nac FROM clientes WHERE id_cliente = p_id_cliente;
    IF v_nac IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN TIMESTAMPDIFF(YEAR, v_nac, CURDATE());
END$$

-- 5. fn_FormatearNombreCompleto: nombre en formato 'Apellido, Nombre'.
DROP FUNCTION IF EXISTS fn_FormatearNombreCompleto$$
CREATE FUNCTION fn_FormatearNombreCompleto(p_id_cliente INT)
RETURNS VARCHAR(210)
READS SQL DATA
BEGIN
    DECLARE v_nombre VARCHAR(100);
    DECLARE v_apellido VARCHAR(100);
    SELECT nombre, apellido INTO v_nombre, v_apellido
      FROM clientes WHERE id_cliente = p_id_cliente;
    RETURN CONCAT(v_apellido, ', ', v_nombre);
END$$

-- 6. fn_EsClienteNuevo: 1 si su primera compra fue en los últimos 30 días.
DROP FUNCTION IF EXISTS fn_EsClienteNuevo$$
CREATE FUNCTION fn_EsClienteNuevo(p_id_cliente INT)
RETURNS TINYINT
READS SQL DATA
BEGIN
    DECLARE v_primera DATETIME;
    SELECT MIN(fecha_venta) INTO v_primera
      FROM ventas WHERE id_cliente = p_id_cliente;
    IF v_primera IS NOT NULL AND v_primera >= NOW() - INTERVAL 30 DAY THEN
        RETURN 1;
    END IF;
    RETURN 0;
END$$

-- 7. fn_CalcularCostoEnvio: costo según el peso total de los productos de la
--    venta ($50 base + $10 por cada kilo; gratis desde 20 kilos).
DROP FUNCTION IF EXISTS fn_CalcularCostoEnvio$$
CREATE FUNCTION fn_CalcularCostoEnvio(p_id_venta INT)
RETURNS DECIMAL(10,2)
READS SQL DATA
BEGIN
    DECLARE v_peso DECIMAL(10,3);
    SELECT COALESCE(SUM(dv.cantidad * p.peso_kg), 0)
      INTO v_peso
      FROM detalle_ventas dv
      JOIN productos p ON p.id_producto = dv.id_producto
     WHERE dv.id_venta = p_id_venta;
    IF v_peso <= 0 THEN
        RETURN 0.00;
    END IF;
    IF v_peso >= 20 THEN
        RETURN 0.00;
    END IF;
    RETURN 50.00 + v_peso * 10.00;
END$$

-- 8. fn_AplicarDescuento: monto con un porcentaje de descuento aplicado.
DROP FUNCTION IF EXISTS fn_AplicarDescuento$$
CREATE FUNCTION fn_AplicarDescuento(p_monto DECIMAL(12,2), p_descuento_pct DECIMAL(5,2))
RETURNS DECIMAL(12,2)
DETERMINISTIC
BEGIN
    RETURN ROUND(p_monto * (1 - p_descuento_pct / 100), 2);
END$$

-- 9. fn_ObtenerUltimaFechaCompra: fecha de la última compra del cliente.
DROP FUNCTION IF EXISTS fn_ObtenerUltimaFechaCompra$$
CREATE FUNCTION fn_ObtenerUltimaFechaCompra(p_id_cliente INT)
RETURNS DATETIME
READS SQL DATA
BEGIN
    DECLARE v_fecha DATETIME;
    SELECT MAX(fecha_venta) INTO v_fecha
      FROM ventas WHERE id_cliente = p_id_cliente;
    RETURN v_fecha;
END$$

-- 10. fn_ValidarFormatoEmail: 1 si el texto tiene formato de correo válido.
DROP FUNCTION IF EXISTS fn_ValidarFormatoEmail$$
CREATE FUNCTION fn_ValidarFormatoEmail(p_email VARCHAR(150))
RETURNS TINYINT
DETERMINISTIC
BEGIN
    IF p_email REGEXP '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$' THEN
        RETURN 1;
    END IF;
    RETURN 0;
END$$

-- 11. fn_ObtenerNombreCategoria: nombre de la categoría de un producto.
DROP FUNCTION IF EXISTS fn_ObtenerNombreCategoria$$
CREATE FUNCTION fn_ObtenerNombreCategoria(p_id_producto INT)
RETURNS VARCHAR(100)
READS SQL DATA
BEGIN
    DECLARE v_nombre VARCHAR(100);
    SELECT c.nombre INTO v_nombre
      FROM productos p
      JOIN categorias c ON c.id_categoria = p.id_categoria
     WHERE p.id_producto = p_id_producto;
    RETURN v_nombre;
END$$

-- 12. fn_ContarVentasCliente: número total de compras (no canceladas).
DROP FUNCTION IF EXISTS fn_ContarVentasCliente$$
CREATE FUNCTION fn_ContarVentasCliente(p_id_cliente INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_total INT;
    SELECT COUNT(*) INTO v_total
      FROM ventas
     WHERE id_cliente = p_id_cliente AND estado <> 'Cancelado';
    RETURN v_total;
END$$

-- 13. fn_CalcularDiasDesdeUltimaCompra: días desde la última compra.
DROP FUNCTION IF EXISTS fn_CalcularDiasDesdeUltimaCompra$$
CREATE FUNCTION fn_CalcularDiasDesdeUltimaCompra(p_id_cliente INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_fecha DATETIME;
    SELECT MAX(fecha_venta) INTO v_fecha
      FROM ventas WHERE id_cliente = p_id_cliente;
    IF v_fecha IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN DATEDIFF(NOW(), v_fecha);
END$$

-- 14. fn_DeterminarEstadoLealtad: Bronce (< 5,000), Plata (< 20,000),
--     Oro (>= 20,000) según gasto total histórico.
DROP FUNCTION IF EXISTS fn_DeterminarEstadoLealtad$$
CREATE FUNCTION fn_DeterminarEstadoLealtad(p_id_cliente INT)
RETURNS VARCHAR(20)
READS SQL DATA
BEGIN
    DECLARE v_gasto DECIMAL(12,2);
    SELECT COALESCE(total_gastado, 0) INTO v_gasto
      FROM clientes WHERE id_cliente = p_id_cliente;
    IF v_gasto >= 20000 THEN
        RETURN 'Oro';
    ELSEIF v_gasto >= 5000 THEN
        RETURN 'Plata';
    ELSE
        RETURN 'Bronce';
    END IF;
END$$

-- 15. fn_GenerarSKU: SKU con prefijo de categoría + iniciales del nombre +
--     consecutivo.
DROP FUNCTION IF EXISTS fn_GenerarSKU$$
CREATE FUNCTION fn_GenerarSKU(p_nombre VARCHAR(200), p_id_categoria INT)
RETURNS VARCHAR(50)
READS SQL DATA
BEGIN
    DECLARE v_prefijo VARCHAR(3);
    DECLARE v_iniciales VARCHAR(3);
    DECLARE v_consecutivo INT;
    SELECT UPPER(LEFT(nombre, 3)) INTO v_prefijo
      FROM categorias WHERE id_categoria = p_id_categoria;
    SET v_iniciales = CONCAT(
        UPPER(SUBSTRING(p_nombre, 1, 1)),
        UPPER(SUBSTRING(REPLACE(p_nombre, ' ', ''), LOCATE(' ', CONCAT(p_nombre, ' ')) + 1, 1))
    );
    SELECT COUNT(*) + 1 INTO v_consecutivo
      FROM productos WHERE id_categoria = p_id_categoria;
    RETURN CONCAT(v_prefijo, '-', v_iniciales, '-', LPAD(v_consecutivo, 3, '0'));
END$$

-- 16. fn_CalcularIVA: IVA (16%) sobre el total de una venta.
DROP FUNCTION IF EXISTS fn_CalcularIVA$$
CREATE FUNCTION fn_CalcularIVA(p_id_venta INT)
RETURNS DECIMAL(12,2)
READS SQL DATA
BEGIN
    RETURN ROUND(fn_CalcularTotalVenta(p_id_venta) * 0.16, 2);
END$$

-- 17. fn_ObtenerStockTotalPorCategoria: suma de stock de una categoría.
DROP FUNCTION IF EXISTS fn_ObtenerStockTotalPorCategoria$$
CREATE FUNCTION fn_ObtenerStockTotalPorCategoria(p_id_categoria INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_stock INT;
    SELECT COALESCE(SUM(stock), 0) INTO v_stock
      FROM productos
     WHERE id_categoria = p_id_categoria AND eliminado = 0;
    RETURN v_stock;
END$$

-- 18. fn_EstimarFechaEntrega: fecha estimada según la ciudad del cliente
--     (2 a 5 días hábiles a partir de mañana).
DROP FUNCTION IF EXISTS fn_EstimarFechaEntrega$$
CREATE FUNCTION fn_EstimarFechaEntrega(p_id_cliente INT)
RETURNS DATE
READS SQL DATA
BEGIN
    DECLARE v_ciudad VARCHAR(100);
    DECLARE v_dias INT;
    SELECT ciudad INTO v_ciudad FROM clientes WHERE id_cliente = p_id_cliente;
    CASE v_ciudad
        WHEN 'Ciudad de Mexico' THEN SET v_dias = 2;
        WHEN 'Guadalajara'      THEN SET v_dias = 3;
        WHEN 'Monterrey'        THEN SET v_dias = 4;
        ELSE SET v_dias = 5;
    END CASE;
    RETURN CURDATE() + INTERVAL v_dias DAY;
END$$

-- 19. fn_ConvertirMoneda: convierte un monto con tasas de cambio fijas
--     (base MXN: USD 0.058, EUR 0.053).
DROP FUNCTION IF EXISTS fn_ConvertirMoneda$$
CREATE FUNCTION fn_ConvertirMoneda(p_monto DECIMAL(12,2), p_moneda VARCHAR(3))
RETURNS DECIMAL(12,2)
DETERMINISTIC
BEGIN
    CASE UPPER(p_moneda)
        WHEN 'MXN' THEN RETURN p_monto;
        WHEN 'USD' THEN RETURN ROUND(p_monto * 0.058, 2);
        WHEN 'EUR' THEN RETURN ROUND(p_monto * 0.053, 2);
        ELSE RETURN NULL;
    END CASE;
END$$

-- 20. fn_ValidarComplejidadContrasena: 1 si cumple longitud >= 8, una mayúscula,
--     una minúscula, un dígito y un carácter especial.
DROP FUNCTION IF EXISTS fn_ValidarComplejidadContrasena$$
CREATE FUNCTION fn_ValidarComplejidadContrasena(p_contrasena VARCHAR(255))
RETURNS TINYINT
DETERMINISTIC
BEGIN
    IF CHAR_LENGTH(p_contrasena) < 8 THEN
        RETURN 0;
    END IF;
    IF p_contrasena NOT REGEXP '[A-Z]' THEN
        RETURN 0;
    END IF;
    IF p_contrasena NOT REGEXP '[a-z]' THEN
        RETURN 0;
    END IF;
    IF p_contrasena NOT REGEXP '[0-9]' THEN
        RETURN 0;
    END IF;
    IF p_contrasena NOT REGEXP '[^A-Za-z0-9]' THEN
        RETURN 0;
    END IF;
    RETURN 1;
END$$

DELIMITER ;
