# Proyecto de Base de Datos para un E-commerce

## Descripción Breve

Este proyecto diseña e implementa el núcleo de una base de datos para una tienda en línea en **MySQL 8.x**. La base gestiona productos, categorías, proveedores, clientes, sucursales y el ciclo completo de vida de las ventas (con precios históricos "congelados" por transacción). Además del esquema y los datos de ejemplo, incluye **20 consultas analíticas**, **20 funciones**, **20 triggers**, **20 eventos programados**, **20 procedimientos almacenados** y un esquema completo de **seguridad con roles, usuarios y permisos**, para demostrar integridad, automatización y capacidad de análisis sobre los datos.

## Integrantes

- [Nombre completo del integrante 1]
- [Nombre completo del integrante 2]
- [Nombre completo del integrante 3]

> Editar esta sección con los nombres reales del equipo antes de la entrega.

## Requisitos

- MySQL 8.0 o superior (los roles y las funciones `JSON_TABLE` requieren la versión 8).
- Cliente `mysql` en línea de comandos.
- Ejecutar los scripts con un usuario con privilegios administrativos (por ejemplo `root` local).

## Instrucciones de Ejecución

Desde la carpeta del repositorio, ejecutar los archivos **en este orden**:

```bash
# 1. Crear la estructura completa y cargar los datos de ejemplo
mysql -u root -p < 01_Esquema_y_Datos.sql

# 2. Ejecutar las 20 consultas de análisis (pueden ejecutarse una a una)
mysql -u root -p < 02_Consultas_Avanzadas.sql

# 3. Crear las 20 funciones
mysql -u root -p < 03_Funciones.sql

# 4. Crear roles, usuarios y permisos
mysql -u root -p < 04_Seguridad.sql

# 5. Crear la tabla de auditoría de precios y los 20 triggers
mysql -u root -p < 05_Triggers.sql

# 6. Crear la tabla de reportes y los 20 eventos (activa el event_scheduler)
mysql -u root -p < 06_Eventos.sql

# 7. Crear los 20 procedimientos almacenados
mysql -u root -p < 07_Procedimientos_Almacenados.sql
```

Notas de ejecución:

- El orden **01 → 02 → ... → 07 es obligatorio**: los scripts posteriores dependen de tablas y rutinas creados en los anteriores.
- `04_Seguridad.sql` instala el componente `validate_password` y ajusta la política de contraseñas; si el componente ya está instalado, esa sentencia puede comentarse.
- `06_Eventos.sql` ejecuta `SET GLOBAL event_scheduler = ON;`, que requiere privilegio `SUPER`/`SYSTEM_VARIABLES_ADMIN`.
- Para verificar la instalación final: `SHOW TABLES FROM ecommerce; SHOW EVENTS FROM ecommerce; SHOW TRIGGERS FROM ecommerce;`

## Estructura del Repositorio

Todos los scripts están en la raíz:

| Archivo | Contenido |
|---|---|
| `01_Esquema_y_Datos.sql` | `CREATE TABLE` de todas las entidades (maestras, transaccionales y de soporte) y `INSERT INTO` con datos de ejemplo estandarizados |
| `02_Consultas_Avanzadas.sql` | Las 20 consultas de análisis, cada una con un comentario que explica la pregunta de negocio que responde |
| `03_Funciones.sql` | Las 20 funciones (`CREATE FUNCTION`) |
| `04_Seguridad.sql` | Roles, usuarios, `GRANT`/`REVOKE`, vistas de seguridad, política de contraseñas y límites de recursos |
| `05_Triggers.sql` | Tabla de auditoría `log_cambios_precio` y los 20 triggers |
| `06_Eventos.sql` | Tabla `reporte_ventas_semanales`, activación del `event_scheduler` y los 20 eventos |
| `07_Procedimientos_Almacenados.sql` | Los 20 procedimientos (`CREATE PROCEDURE`) |

## Modelo de Datos (resumen)

- **Productos** (precio, costo, stock con mínimo y umbral, SKU, peso, ubicación, categoría, proveedor, activo/soft-delete).
- **Categorías** (jerarquía por descripción, contador de productos), **Proveedores**, **Sucursales**.
- **Clientes** (email único, contraseña hasheada, dirección, ciudad, sucursal, referidos, total gastado, nivel de lealtad).
- **Ventas** (encabezado con estado `ENUM` y total) y **Detalle de Ventas** (líneas con `cantidad` y `precio_unitario_congelado`: el precio histórico de la compra).
- Tablas de soporte: carritos, visitas, promociones, reseñas, alertas, auditoría, archivos y logs.

Relaciones: categoría→productos y proveedor→productos (1:N), cliente→ventas (1:N), ventas↔productos (N:N resuelta por `detalle_ventas`).

## Seguridad (resumen)

Roles: `Administrador_Sistema`, `Gerente_Marketing`, `Analista_Datos` (solo lectura, sin `DELETE`/`TRUNCATE`, con límite de 500 consultas/hora), `Empleado_Inventario` (solo `UPDATE` de `stock` y `ubicacion`, nunca `precio`), `Atencion_Cliente`, `Auditor_Financiero` y `Visitante`. Incluye la vista `v_info_clientes_basica` (oculta datos sensibles), la vista `v_ventas_sucursal` (aislamiento por sucursal), política de contraseñas (`validate_password`), caducidad de credenciales, `root` restringido a conexiones locales y monitoreo de inicios de sesión fallidos vía `performance_schema.host_cache`.

## Pruebas Rápidas Sugeridas

```sql
USE ecommerce;

-- Venta transaccional completa (los triggers descuentan stock y consolidan totales)
CALL sp_RealizarNuevaVenta(1, 1, '[{"id_producto": 3, "cantidad": 1}, {"id_producto": 6, "cantidad": 2}]');

-- Verificación
SELECT * FROM ventas ORDER BY id_venta DESC LIMIT 1;
SELECT * FROM productos WHERE id_producto IN (3, 6);
SELECT * FROM log_cambios_estado ORDER BY id_log DESC LIMIT 1;

-- Otros ejemplos
CALL sp_ObtenerDashboardAdmin();
SELECT fn_DeterminarEstadoLealtad(1), fn_CalcularTotalVenta(1);
CALL sp_BuscarProductos('laptop', NULL, NULL, NULL, 1);
```
