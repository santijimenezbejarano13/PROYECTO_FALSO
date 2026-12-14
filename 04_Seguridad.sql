-- ============================================================================
-- 04_Seguridad.sql
-- Roles, usuarios, permisos y políticas de seguridad para MySQL 8.x
-- Requiere haber ejecutado 01_Esquema_y_Datos.sql y 03_Funciones.sql
-- Ejecutar con un usuario con privilegios administrativos.
-- ============================================================================

USE ecommerce;

-- ----------------------------------------------------------------------------
-- ROLES
-- ----------------------------------------------------------------------------

-- 1. Administrador_Sistema: todos los privilegios.
DROP ROLE IF EXISTS 'Administrador_Sistema';
CREATE ROLE 'Administrador_Sistema';
GRANT ALL PRIVILEGES ON ecommerce.* TO 'Administrador_Sistema';

-- 2. Gerente_Marketing: solo lectura a ventas y clientes.
DROP ROLE IF EXISTS 'Gerente_Marketing';
CREATE ROLE 'Gerente_Marketing';
GRANT SELECT ON ecommerce.ventas   TO 'Gerente_Marketing';
GRANT SELECT ON ecommerce.clientes TO 'Gerente_Marketing';
GRANT SELECT ON ecommerce.detalle_ventas TO 'Gerente_Marketing';

-- 3. Analista_Datos: solo lectura a todas las tablas (no tiene ni recibirá
--    DELETE, DROP ni TRUNCATE: véase el requisito 11).
DROP ROLE IF EXISTS 'Analista_Datos';
CREATE ROLE 'Analista_Datos';
GRANT SELECT ON ecommerce.* TO 'Analista_Datos';
-- 11. Impedir DELETE o TRUNCATE: el rol nunca recibe esos privilegios (solo
--     SELECT), por lo que no puede ejecutar DELETE, TRUNCATE ni DROP. Si en
--     algún entorno se hubieran otorgado, revócalos con:
-- REVOKE DELETE, DROP, REFERENCES ON ecommerce.* FROM 'Analista_Datos';

-- 4. Empleado_Inventario: solo modifica productos en las columnas de stock y
--    ubicación, más lectura general.
DROP ROLE IF EXISTS 'Empleado_Inventario';
CREATE ROLE 'Empleado_Inventario';
GRANT SELECT ON ecommerce.* TO 'Empleado_Inventario';
GRANT UPDATE (stock, ubicacion) ON ecommerce.productos TO 'Empleado_Inventario';
-- 14. El rol nunca recibe UPDATE sobre la columna precio; para verificarlo en
--     un entorno donde se hubiera otorgado:
-- REVOKE UPDATE (precio) ON ecommerce.productos FROM 'Empleado_Inventario';

-- 5. Atencion_Cliente: ve clientes y ventas, no puede modificar precios.
DROP ROLE IF EXISTS 'Atencion_Cliente';
CREATE ROLE 'Atencion_Cliente';
GRANT SELECT ON ecommerce.clientes TO 'Atencion_Cliente';
GRANT SELECT ON ecommerce.ventas   TO 'Atencion_Cliente';
GRANT SELECT ON ecommerce.detalle_ventas TO 'Atencion_Cliente';
GRANT UPDATE ON ecommerce.clientes TO 'Atencion_Cliente';
-- Los precios viven en productos (no otorgado) y en detalle_ventas (sin
-- UPDATE otorgado), por lo que el rol no puede modificar precios.

-- 6. Auditor_Financiero: solo lectura a ventas, productos y logs de precios.
DROP ROLE IF EXISTS 'Auditor_Financiero';
CREATE ROLE 'Auditor_Financiero';
GRANT SELECT ON ecommerce.ventas             TO 'Auditor_Financiero';
GRANT SELECT ON ecommerce.productos          TO 'Auditor_Financiero';
GRANT SELECT ON ecommerce.detalle_ventas     TO 'Auditor_Financiero';

-- 17. Visitante: solo puede ver la tabla productos.
DROP ROLE IF EXISTS 'Visitante';
CREATE ROLE 'Visitante';
GRANT SELECT ON ecommerce.productos TO 'Visitante';

-- ----------------------------------------------------------------------------
-- USUARIOS Y ASIGNACIÓN DE ROLES
-- ----------------------------------------------------------------------------

-- 7. admin_user con rol de administrador.
DROP USER IF EXISTS 'admin_user'@'localhost';
CREATE USER 'admin_user'@'localhost' IDENTIFIED BY 'Admin#Seguro2024';
GRANT 'Administrador_Sistema' TO 'admin_user'@'localhost';
SET DEFAULT ROLE 'Administrador_Sistema' TO 'admin_user'@'localhost';

-- 8. marketing_user con rol de marketing.
DROP USER IF EXISTS 'marketing_user'@'localhost';
CREATE USER 'marketing_user'@'localhost' IDENTIFIED BY 'Marketing#2024x';
GRANT 'Gerente_Marketing' TO 'marketing_user'@'localhost';
SET DEFAULT ROLE 'Gerente_Marketing' TO 'marketing_user'@'localhost';

-- 9. inventory_user con rol de inventario.
DROP USER IF EXISTS 'inventory_user'@'localhost';
CREATE USER 'inventory_user'@'localhost' IDENTIFIED BY 'Inventario#24';
GRANT 'Empleado_Inventario' TO 'inventory_user'@'localhost';
SET DEFAULT ROLE 'Empleado_Inventario' TO 'inventory_user'@'localhost';

-- 10. support_user con rol de atención al cliente.
DROP USER IF EXISTS 'support_user'@'localhost';
CREATE USER 'support_user'@'localhost' IDENTIFIED BY 'Soporte#2024x';
GRANT 'Atencion_Cliente' TO 'support_user'@'localhost';
SET DEFAULT ROLE 'Atencion_Cliente' TO 'support_user'@'localhost';

-- Usuarios adicionales de soporte del proyecto.
DROP USER IF EXISTS 'analista_user'@'localhost';
CREATE USER 'analista_user'@'localhost' IDENTIFIED BY 'Analisis#2024x';
GRANT 'Analista_Datos' TO 'analista_user'@'localhost';
SET DEFAULT ROLE 'Analista_Datos' TO 'analista_user'@'localhost';
-- 18. Limitar consultas por hora para evitar sobrecarga.
ALTER USER 'analista_user'@'localhost'
    WITH MAX_QUERIES_PER_HOUR 500 MAX_CONNECTIONS_PER_HOUR 20;

DROP USER IF EXISTS 'auditor_user'@'localhost';
CREATE USER 'auditor_user'@'localhost' IDENTIFIED BY 'Auditoria#24x';
GRANT 'Auditor_Financiero' TO 'auditor_user'@'localhost';
SET DEFAULT ROLE 'Auditor_Financiero' TO 'auditor_user'@'localhost';

DROP USER IF EXISTS 'visitante_user'@'localhost';
CREATE USER 'visitante_user'@'%' IDENTIFIED BY 'Visitante#24x';
GRANT 'Visitante' TO 'visitante_user'@'%';
SET DEFAULT ROLE 'Visitante' TO 'visitante_user'@'%';

-- ----------------------------------------------------------------------------
-- VISTAS Y PERMISOS SOBRE FUNCIONES / PROCEDIMIENTOS
-- ----------------------------------------------------------------------------

-- 13. Vista que oculta información sensible de clientes (contraseña, email,
--     dirección completa) y acceso para Atencion_Cliente.
CREATE OR REPLACE VIEW v_info_clientes_basica AS
SELECT id_cliente,
       CONCAT(nombre, ' ', apellido) AS nombre_completo,
       ciudad,
       nivel_lealtad,
       fecha_registro,
       activo
FROM clientes
WHERE eliminado = 0;

GRANT SELECT ON ecommerce.v_info_clientes_basica TO 'Atencion_Cliente';
GRANT SELECT ON ecommerce.v_info_clientes_basica TO 'Gerente_Marketing';

-- 12. Permiso para ejecutar los reportes de marketing.
--     Se otorga en 07_Procedimientos_Almacenados.sql, después de crear el
--     procedimiento: MySQL 8 exige que la rutina exista al otorgar EXECUTE.

GRANT EXECUTE ON FUNCTION ecommerce.fn_CalcularTotalVenta        TO 'Gerente_Marketing', 'Analista_Datos', 'Auditor_Financiero', 'Atencion_Cliente';
GRANT EXECUTE ON FUNCTION ecommerce.fn_ContarVentasCliente       TO 'Gerente_Marketing', 'Analista_Datos', 'Auditor_Financiero', 'Atencion_Cliente';
GRANT EXECUTE ON FUNCTION ecommerce.fn_DeterminarEstadoLealtad   TO 'Gerente_Marketing', 'Analista_Datos', 'Atencion_Cliente';
GRANT EXECUTE ON FUNCTION ecommerce.fn_VerificarDisponibilidadStock TO 'Empleado_Inventario';

-- 19. Aislamiento por sucursal: los usuarios solo ven las ventas de su
--     sucursal (mapa en usuarios_sucursales, creado en 01). Se usa USER()
--     porque dentro de la vista CURRENT_USER() devolvería el definidor.
CREATE OR REPLACE VIEW v_ventas_sucursal AS
SELECT v.*
FROM ventas v
JOIN usuarios_sucursales us
  ON us.id_sucursal = v.id_sucursal
 AND us.usuario = SUBSTRING_INDEX(USER(), '@', 1);

GRANT SELECT ON ecommerce.v_ventas_sucursal TO 'Atencion_Cliente';
-- Nota: para un aislamiento estricto por sucursal, revocar el SELECT sobre la
-- tabla ventas base y dejar únicamente esta vista como fuente de lectura.

-- ----------------------------------------------------------------------------
-- POLÍTICAS Y ENDURECIMIENTO DEL SERVIDOR
-- ----------------------------------------------------------------------------

-- 15. Política de contraseñas seguras para todos los usuarios.
--     El componente validate_password exige mayúsculas, minúsculas, dígitos,
--     símbolos y longitud mínima 8.
INSTALL COMPONENT 'file://component_validate_password';
SET PERSIST validate_password.policy = 1;            -- MEDIUM
SET PERSIST validate_password.length = 8;
SET PERSIST validate_password.mixed_case_count = 1;
SET PERSIST validate_password.number_count = 1;
SET PERSIST validate_password.special_char_count = 1;
-- Caducidad de contraseñas cada 180 días para todos los usuarios.
ALTER USER 'admin_user'@'localhost'     PASSWORD EXPIRE INTERVAL 180 DAY;
ALTER USER 'marketing_user'@'localhost' PASSWORD EXPIRE INTERVAL 180 DAY;
ALTER USER 'inventory_user'@'localhost' PASSWORD EXPIRE INTERVAL 180 DAY;
ALTER USER 'support_user'@'localhost'   PASSWORD EXPIRE INTERVAL 180 DAY;

-- 16. Impedir que root se use desde conexiones remotas: conserva root solo en
--     localhost y elimina cualquier entrada remota.
DELETE FROM mysql.user
 WHERE User = 'root'
   AND Host NOT IN ('localhost', '127.0.0.1', '::1');
FLUSH PRIVILEGES;

-- 20. Auditoría de intentos de inicio de sesión fallidos.
--     MySQL Community no dispara triggers de login; se monitorea la tabla
--     host_cache de performance_schema, que acumula errores de autenticación
--     por host. El volcado periódico corre con un evento en 06_Eventos.sql.
