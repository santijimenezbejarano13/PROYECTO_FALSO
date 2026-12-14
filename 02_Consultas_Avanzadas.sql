-- ============================================================================
-- 02_Consultas_Avanzadas.sql
-- 20 consultas de analisis y reporteo sobre la base ecommerce (MySQL 8.x)
-- Requiere haber ejecutado 01_Esquema_y_Datos.sql
-- ============================================================================

USE ecommerce;

-- 1. Top 10 Productos Más Vendidos: ranking de los 10 productos que han
--    generado más ingresos (cantidad * precio congelado).
SELECT p.id_producto, p.nombre,
       SUM(dv.cantidad) AS unidades_vendidas,
       SUM(dv.cantidad * dv.precio_unitario_congelado) AS ingresos_totales
FROM detalle_ventas dv
JOIN productos p ON p.id_producto = dv.id_producto
GROUP BY p.id_producto, p.nombre
ORDER BY ingresos_totales DESC
LIMIT 10;

-- 2. Productos con Bajas Ventas: productos en el 10% inferior de ingresos,
--    candidatos a descontinuación.
SELECT id_producto, nombre, ingresos_totales
FROM (
    SELECT p.id_producto, p.nombre,
           COALESCE(SUM(dv.cantidad * dv.precio_unitario_congelado), 0) AS ingresos_totales,
           NTILE(10) OVER (ORDER BY COALESCE(SUM(dv.cantidad * dv.precio_unitario_congelado), 0)) AS decil
    FROM productos p
    LEFT JOIN detalle_ventas dv ON dv.id_producto = p.id_producto
    GROUP BY p.id_producto, p.nombre
) t
WHERE decil = 1
ORDER BY ingresos_totales ASC;

-- 3. Clientes VIP: los 5 clientes con mayor valor de vida (LTV = gasto total
--    histórico en ventas no canceladas).
SELECT c.id_cliente, c.nombre, c.apellido,
       SUM(v.total) AS ltv
FROM clientes c
JOIN ventas v ON v.id_cliente = c.id_cliente AND v.estado <> 'Cancelado'
GROUP BY c.id_cliente, c.nombre, c.apellido
ORDER BY ltv DESC
LIMIT 5;

-- 4. Análisis de Ventas Mensuales: ventas totales agrupadas por mes y año.
SELECT YEAR(v.fecha_venta) AS anio,
       MONTH(v.fecha_venta) AS mes,
       COUNT(*) AS num_ventas,
       SUM(v.total) AS total_vendido
FROM ventas v
WHERE v.estado <> 'Cancelado'
GROUP BY YEAR(v.fecha_venta), MONTH(v.fecha_venta)
ORDER BY anio, mes;

-- 5. Crecimiento de Clientes: número de clientes nuevos por trimestre.
SELECT YEAR(c.fecha_registro) AS anio,
       QUARTER(c.fecha_registro) AS trimestre,
       COUNT(*) AS nuevos_clientes
FROM clientes c
GROUP BY YEAR(c.fecha_registro), QUARTER(c.fecha_registro)
ORDER BY anio, trimestre;

-- 6. Tasa de Compra Repetida: porcentaje de clientes con más de una compra.
SELECT ROUND(100 * SUM(compradores_repetidos) / COUNT(*), 2) AS pct_compra_repetida
FROM (
    SELECT c.id_cliente,
           (COUNT(DISTINCT v.id_venta) > 1) AS compradores_repetidos
    FROM clientes c
    JOIN ventas v ON v.id_cliente = c.id_cliente
    GROUP BY c.id_cliente
) t;

-- 7. Productos Comprados Juntos Frecuentemente: pares de productos que aparecen
--    en la misma venta, ordenados por frecuencia.
SELECT p1.nombre AS producto_a,
       p2.nombre AS producto_b,
       COUNT(*) AS veces_juntos
FROM detalle_ventas dv1
JOIN detalle_ventas dv2
     ON dv1.id_venta = dv2.id_venta AND dv1.id_producto < dv2.id_producto
JOIN productos p1 ON p1.id_producto = dv1.id_producto
JOIN productos p2 ON p2.id_producto = dv2.id_producto
GROUP BY p1.nombre, p2.nombre
ORDER BY veces_juntos DESC
LIMIT 10;

-- 8. Rotación de Inventario: unidades vendidas contra stock promedio,
--    por categoría.
SELECT cat.nombre AS categoria,
       COALESCE(SUM(dv.cantidad), 0) AS unidades_vendidas,
       SUM(p.stock) AS stock_actual,
       ROUND(COALESCE(SUM(dv.cantidad), 0) / NULLIF(SUM(p.stock), 0), 3) AS tasa_rotacion
FROM categorias cat
JOIN productos p ON p.id_categoria = cat.id_categoria
LEFT JOIN detalle_ventas dv ON dv.id_producto = p.id_producto
GROUP BY cat.nombre
ORDER BY tasa_rotacion DESC;

-- 9. Productos que Necesitan Reabastecimiento: stock por debajo del umbral.
SELECT p.id_producto, p.nombre, p.sku, p.stock, p.stock_minimo,
       (p.stock_minimo - p.stock) AS faltante
FROM productos p
WHERE p.stock < p.stock_minimo AND p.activo = 1
ORDER BY faltante DESC;

-- 10. Análisis de Carrito Abandonado (simulado): clientes con artículos en el
--     carrito sin compra completada en los últimos 30 días.
SELECT c.id_cliente, c.nombre, c.apellido,
       SUM(car.cantidad) AS articulos_en_carrito,
       MAX(car.fecha_agregado) AS ultima_agregacion
FROM carritos car
JOIN clientes c ON c.id_cliente = car.id_cliente
WHERE car.procesado = 0
  AND car.fecha_agregado >= NOW() - INTERVAL 30 DAY
  AND NOT EXISTS (
      SELECT 1 FROM ventas v
      WHERE v.id_cliente = c.id_cliente
        AND v.estado = 'Entregado'
        AND v.fecha_venta >= car.fecha_agregado
  )
GROUP BY c.id_cliente, c.nombre, c.apellido;

-- 11. Rendimiento de Proveedores: proveedores clasificados por volumen de
--     ventas (ingresos) de sus productos.
SELECT pr.id_proveedor, pr.nombre,
       COUNT(DISTINCT p.id_producto) AS productos_suministrados,
       COALESCE(SUM(dv.cantidad), 0) AS unidades_vendidas,
       COALESCE(SUM(dv.cantidad * dv.precio_unitario_congelado), 0) AS ingresos_generados
FROM proveedores pr
LEFT JOIN productos p ON p.id_proveedor = pr.id_proveedor
LEFT JOIN detalle_ventas dv ON dv.id_producto = p.id_producto
GROUP BY pr.id_proveedor, pr.nombre
ORDER BY ingresos_generados DESC;

-- 12. Análisis Geográfico de Ventas: ventas agrupadas por ciudad del cliente.
SELECT c.ciudad, c.region,
       COUNT(v.id_venta) AS num_ventas,
       COALESCE(SUM(v.total), 0) AS total_vendido
FROM ventas v
JOIN clientes c ON c.id_cliente = v.id_cliente
WHERE v.estado <> 'Cancelado'
GROUP BY c.ciudad, c.region
ORDER BY total_vendido DESC;

-- 13. Ventas por Hora del Día: horas pico de compra para marketing.
SELECT HOUR(v.fecha_venta) AS hora,
       COUNT(*) AS num_ventas,
       COALESCE(SUM(v.total), 0) AS total_vendido
FROM ventas v
WHERE v.estado <> 'Cancelado'
GROUP BY HOUR(v.fecha_venta)
ORDER BY num_ventas DESC;

-- 14. Impacto de Promociones: ventas de un producto antes, durante y después
--     de una campaña de descuento (parámetro: producto 6).
SELECT
    CASE
        WHEN p.fecha_inicio IS NULL THEN 'Sin campaña'
        WHEN v.fecha_venta < p.fecha_inicio THEN 'Antes'
        WHEN v.fecha_venta BETWEEN p.fecha_inicio AND p.fecha_fin THEN 'Durante'
        ELSE 'Despues'
    END AS periodo,
    COUNT(dv.id_detalle) AS unidades_vendidas,
    COALESCE(SUM(dv.cantidad * dv.precio_unitario_congelado), 0) AS ingresos
FROM promociones p
LEFT JOIN ventas v
      ON v.fecha_venta BETWEEN p.fecha_inicio - INTERVAL 60 DAY
                           AND p.fecha_fin + INTERVAL 60 DAY
     AND v.estado <> 'Cancelado'
LEFT JOIN detalle_ventas dv
      ON dv.id_venta = v.id_venta AND dv.id_producto = p.id_producto
WHERE p.id_producto = 6
GROUP BY periodo;

-- 15. Análisis de Cohort: retención de clientes mes a mes desde su primera
--     compra (meses con actividad posterior al mes de cohorte).
SELECT
    DATE_FORMAT(primera.compra_inicial, '%Y-%m') AS cohorte,
    DATE_FORMAT(v.fecha_venta, '%Y-%m') AS mes_actividad,
    COUNT(DISTINCT v.id_cliente) AS clientes_activos
FROM (
    SELECT id_cliente, MIN(fecha_venta) AS compra_inicial
    FROM ventas
    GROUP BY id_cliente
) primera
JOIN ventas v
     ON v.id_cliente = primera.id_cliente
    AND DATE_FORMAT(v.fecha_venta, '%Y-%m') >= DATE_FORMAT(primera.compra_inicial, '%Y-%m')
GROUP BY cohorte, mes_actividad
ORDER BY cohorte, mes_actividad;

-- 16. Margen de Beneficio por Producto: margen absoluto y porcentual usando
--     precio actual y costo.
SELECT p.id_producto, p.nombre, p.precio, p.costo,
       (p.precio - p.costo) AS margen_absoluto,
       ROUND(100 * (p.precio - p.costo) / p.precio, 2) AS margen_pct
FROM productos p
ORDER BY margen_pct DESC;

-- 17. Tiempo Promedio Entre Compras: días promedio entre compras consecutivas
--     por cliente.
SELECT c.id_cliente, c.nombre, c.apellido,
       ROUND(AVG(dias_entre_compras), 1) AS dias_promedio
FROM (
    SELECT id_cliente,
           DATEDIFF(fecha_venta, LAG(fecha_venta) OVER (PARTITION BY id_cliente ORDER BY fecha_venta)) AS dias_entre_compras
    FROM ventas
    WHERE estado <> 'Cancelado'
) x
JOIN clientes c ON c.id_cliente = x.id_cliente
WHERE x.dias_entre_compras IS NOT NULL
GROUP BY c.id_cliente, c.nombre, c.apellido
ORDER BY dias_promedio;

-- 18. Productos Más Vistos vs. Comprados: comparación de visitas contra
--     unidades vendidas.
SELECT p.id_producto, p.nombre,
       (SELECT COUNT(*) FROM visitas_productos vp WHERE vp.id_producto = p.id_producto) AS visitas,
       COALESCE(SUM(dv.cantidad), 0) AS unidades_compradas
FROM productos p
LEFT JOIN detalle_ventas dv ON dv.id_producto = p.id_producto
GROUP BY p.id_producto, p.nombre
ORDER BY visitas DESC;

-- 19. Segmentación de Clientes (RFM): recencia (días desde última compra),
--     frecuencia (número de compras) y monetario (gasto total), con quintiles.
SELECT c.id_cliente, c.nombre, c.apellido,
       DATEDIFF(NOW(), MAX(v.fecha_venta)) AS recencia_dias,
       COUNT(DISTINCT v.id_venta) AS frecuencia,
       SUM(v.total) AS monetario,
       NTILE(5) OVER (ORDER BY MAX(v.fecha_venta) DESC) AS r_quintil,
       NTILE(5) OVER (ORDER BY COUNT(DISTINCT v.id_venta)) AS f_quintil,
       NTILE(5) OVER (ORDER BY SUM(v.total)) AS m_quintil
FROM clientes c
JOIN ventas v ON v.id_cliente = c.id_cliente AND v.estado <> 'Cancelado'
GROUP BY c.id_cliente, c.nombre, c.apellido
ORDER BY monetario DESC;

-- 20. Predicción de Demanda Simple: proyección de ventas del próximo mes para
--     una categoría (promedio móvil de los últimos 3 meses por categoría 2).
SELECT cat.nombre AS categoria,
       YEAR(v.fecha_venta) AS anio,
       MONTH(v.fecha_venta) AS mes,
       SUM(dv.cantidad) AS unidades_vendidas,
       ROUND(
           AVG(SUM(dv.cantidad)) OVER (
               ORDER BY YEAR(v.fecha_venta), MONTH(v.fecha_venta)
               ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
           ), 1
       ) AS proyeccion_prox_mes
FROM ventas v
JOIN detalle_ventas dv ON dv.id_venta = v.id_venta
JOIN productos p ON p.id_producto = dv.id_producto
JOIN categorias cat ON cat.id_categoria = p.id_categoria
WHERE v.estado <> 'Cancelado' AND cat.id_categoria = 2
GROUP BY cat.nombre, YEAR(v.fecha_venta), MONTH(v.fecha_venta)
ORDER BY anio, mes;
