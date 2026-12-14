-- ============================================================================
-- 01_Esquema_y_Datos.sql
-- Proyecto de Base de Datos para un E-commerce (MySQL 8.x)
-- Crea la estructura completa de la base de datos y carga los datos de ejemplo.
-- Ejecutar con un usuario con privilegios (root o equivalente).
-- ============================================================================

DROP DATABASE IF EXISTS ecommerce;
CREATE DATABASE ecommerce CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE ecommerce;

-- ----------------------------------------------------------------------------
-- TABLAS MAESTRAS
-- ----------------------------------------------------------------------------

CREATE TABLE sucursales (
    id_sucursal      INT AUTO_INCREMENT PRIMARY KEY,
    nombre           VARCHAR(100) NOT NULL,
    ciudad           VARCHAR(100) NOT NULL,
    direccion        VARCHAR(255)
) ENGINE=InnoDB;

CREATE TABLE categorias (
    id_categoria     INT AUTO_INCREMENT PRIMARY KEY,
    nombre           VARCHAR(100) NOT NULL UNIQUE,
    descripcion      TEXT,
    num_productos    INT NOT NULL DEFAULT 0
) ENGINE=InnoDB;

CREATE TABLE proveedores (
    id_proveedor      INT AUTO_INCREMENT PRIMARY KEY,
    nombre            VARCHAR(150) NOT NULL,
    email_contacto    VARCHAR(150) UNIQUE,
    telefono_contacto VARCHAR(30)
) ENGINE=InnoDB;

CREATE TABLE clientes (
    id_cliente            INT AUTO_INCREMENT PRIMARY KEY,
    nombre                VARCHAR(100) NOT NULL,
    apellido              VARCHAR(100) NOT NULL,
    email                 VARCHAR(150) NOT NULL UNIQUE,
    contrasena            VARCHAR(255) NOT NULL,
    direccion_envio       VARCHAR(255),
    ciudad                VARCHAR(100),
    region                VARCHAR(100),
    fecha_nacimiento      DATE,
    id_sucursal           INT,
    id_cliente_referido   INT,
    total_gastado         DECIMAL(12,2) NOT NULL DEFAULT 0,
    fecha_ultimo_pedido   DATETIME,
    nivel_lealtad         VARCHAR(20) NOT NULL DEFAULT 'Bronce',
    fecha_registro        DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    activo                TINYINT(1) NOT NULL DEFAULT 1,
    eliminado             TINYINT(1) NOT NULL DEFAULT 0,
    fecha_eliminado       DATETIME,
    CONSTRAINT fk_clientes_sucursal   FOREIGN KEY (id_sucursal) REFERENCES sucursales(id_sucursal),
    CONSTRAINT fk_clientes_referido   FOREIGN KEY (id_cliente_referido) REFERENCES clientes(id_cliente)
) ENGINE=InnoDB;

CREATE TABLE productos (
    id_producto        INT AUTO_INCREMENT PRIMARY KEY,
    nombre             VARCHAR(200) NOT NULL UNIQUE,
    descripcion        TEXT,
    precio             DECIMAL(10,2) NOT NULL CHECK (precio > 0),
    costo              DECIMAL(10,2) NOT NULL CHECK (costo >= 0),
    stock              INT NOT NULL DEFAULT 0 CHECK (stock >= 0),
    stock_minimo       INT NOT NULL DEFAULT 5,
    sku                VARCHAR(50) NOT NULL UNIQUE,
    peso_kg            DECIMAL(8,3) NOT NULL DEFAULT 0.500,
    ubicacion          VARCHAR(50),
    id_categoria       INT,
    id_proveedor       INT,
    fecha_creacion     DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    fecha_modificacion DATETIME,
    activo             TINYINT(1) NOT NULL DEFAULT 1,
    eliminado          TINYINT(1) NOT NULL DEFAULT 0,
    fecha_eliminado    DATETIME,
    CONSTRAINT fk_productos_categoria  FOREIGN KEY (id_categoria) REFERENCES categorias(id_categoria),
    CONSTRAINT fk_productos_proveedor  FOREIGN KEY (id_proveedor) REFERENCES proveedores(id_proveedor),
    INDEX idx_productos_categoria (id_categoria),
    INDEX idx_productos_proveedor (id_proveedor)
) ENGINE=InnoDB;

-- ----------------------------------------------------------------------------
-- TRANSACCIONES
-- ----------------------------------------------------------------------------

CREATE TABLE ventas (
    id_venta       INT AUTO_INCREMENT PRIMARY KEY,
    id_cliente     INT NOT NULL,
    id_sucursal    INT,
    fecha_venta    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    estado         ENUM('Pendiente de Pago','Procesando','Enviado','Entregado','Cancelado') NOT NULL DEFAULT 'Pendiente de Pago',
    total          DECIMAL(12,2) NOT NULL DEFAULT 0,
    CONSTRAINT fk_ventas_cliente   FOREIGN KEY (id_cliente) REFERENCES clientes(id_cliente),
    CONSTRAINT fk_ventas_sucursal  FOREIGN KEY (id_sucursal) REFERENCES sucursales(id_sucursal),
    INDEX idx_ventas_cliente (id_cliente),
    INDEX idx_ventas_fecha (fecha_venta)
) ENGINE=InnoDB;

CREATE TABLE detalle_ventas (
    id_detalle                INT AUTO_INCREMENT PRIMARY KEY,
    id_venta                  INT NOT NULL,
    id_producto               INT NOT NULL,
    cantidad                  INT NOT NULL CHECK (cantidad > 0),
    precio_unitario_congelado DECIMAL(10,2) NOT NULL CHECK (precio_unitario_congelado > 0),
    CONSTRAINT fk_detalle_venta     FOREIGN KEY (id_venta) REFERENCES ventas(id_venta) ON DELETE CASCADE,
    CONSTRAINT fk_detalle_producto  FOREIGN KEY (id_producto) REFERENCES productos(id_producto),
    UNIQUE KEY uq_venta_producto (id_venta, id_producto),
    INDEX idx_detalle_producto (id_producto)
) ENGINE=InnoDB;

-- ----------------------------------------------------------------------------
-- TABLAS COMPLEMENTARIAS
-- ----------------------------------------------------------------------------

CREATE TABLE carritos (
    id_carrito     INT AUTO_INCREMENT PRIMARY KEY,
    id_cliente     INT NOT NULL,
    id_producto    INT NOT NULL,
    cantidad       INT NOT NULL DEFAULT 1,
    fecha_agregado DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    procesado      TINYINT(1) NOT NULL DEFAULT 0,
    CONSTRAINT fk_carritos_cliente   FOREIGN KEY (id_cliente) REFERENCES clientes(id_cliente),
    CONSTRAINT fk_carritos_producto  FOREIGN KEY (id_producto) REFERENCES productos(id_producto)
) ENGINE=InnoDB;

CREATE TABLE visitas_productos (
    id_visita   INT AUTO_INCREMENT PRIMARY KEY,
    id_producto INT NOT NULL,
    id_cliente  INT,
    fecha_visita DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_visitas_producto FOREIGN KEY (id_producto) REFERENCES productos(id_producto)
) ENGINE=InnoDB;

CREATE TABLE promociones (
    id_promocion  INT AUTO_INCREMENT PRIMARY KEY,
    id_producto   INT NOT NULL,
    descripcion   VARCHAR(255),
    descuento_pct DECIMAL(5,2) NOT NULL,
    fecha_inicio  DATETIME NOT NULL,
    fecha_fin     DATETIME NOT NULL,
    activa        TINYINT(1) NOT NULL DEFAULT 1,
    CONSTRAINT fk_promos_producto FOREIGN KEY (id_producto) REFERENCES productos(id_producto)
) ENGINE=InnoDB;

CREATE TABLE resenas (
    id_resena    INT AUTO_INCREMENT PRIMARY KEY,
    id_producto  INT NOT NULL,
    id_cliente   INT NOT NULL,
    calificacion TINYINT NOT NULL CHECK (calificacion BETWEEN 1 AND 5),
    comentario   TEXT,
    fecha_resena DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_resenas_producto FOREIGN KEY (id_producto) REFERENCES productos(id_producto),
    CONSTRAINT fk_resenas_cliente  FOREIGN KEY (id_cliente) REFERENCES clientes(id_cliente),
    UNIQUE KEY uq_resena_cliente_producto (id_producto, id_cliente)
) ENGINE=InnoDB;

CREATE TABLE alertas_stock (
    id_alerta    INT AUTO_INCREMENT PRIMARY KEY,
    id_producto  INT NOT NULL,
    stock_actual INT NOT NULL,
    mensaje      VARCHAR(255),
    fecha_alerta DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE auditoria_clientes (
    id_audit      INT AUTO_INCREMENT PRIMARY KEY,
    id_cliente    INT NOT NULL,
    nombre        VARCHAR(200),
    email         VARCHAR(150),
    accion        VARCHAR(50) NOT NULL,
    fecha_evento  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE log_cambios_estado (
    id_log        INT AUTO_INCREMENT PRIMARY KEY,
    id_venta      INT NOT NULL,
    estado_anterior VARCHAR(50),
    estado_nuevo    VARCHAR(50),
    fecha_cambio  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE archivo_ventas (
    id_venta      INT NOT NULL PRIMARY KEY,
    id_cliente    INT,
    fecha_venta   DATETIME,
    estado        VARCHAR(50),
    total         DECIMAL(12,2),
    fecha_archivo DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE archivo_detalle_ventas (
    id_detalle                INT NOT NULL PRIMARY KEY,
    id_venta                  INT NOT NULL,
    id_producto               INT NOT NULL,
    cantidad                  INT,
    precio_unitario_congelado DECIMAL(10,2),
    fecha_archivo             DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE logs_permisos (
    id_log       INT AUTO_INCREMENT PRIMARY KEY,
    checksum_anterior CHAR(64),
    checksum_nuevo    CHAR(64),
    fecha_deteccion   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE log_inicios_sesion_fallidos (
    id_log       INT AUTO_INCREMENT PRIMARY KEY,
    host         VARCHAR(255),
    errores      INT,
    fecha_registro DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE usuarios_sucursales (
    usuario     VARCHAR(100) NOT NULL PRIMARY KEY,
    id_sucursal INT NOT NULL,
    CONSTRAINT fk_usu_sucursal FOREIGN KEY (id_sucursal) REFERENCES sucursales(id_sucursal)
) ENGINE=InnoDB;

CREATE TABLE tabla_temporal_limpieza (
    id_temp  INT AUTO_INCREMENT PRIMARY KEY,
    dato     VARCHAR(255),
    fecha    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE lista_reabastecimiento (
    id_lista     INT AUTO_INCREMENT PRIMARY KEY,
    id_producto  INT NOT NULL,
    stock_actual INT NOT NULL,
    stock_minimo INT NOT NULL,
    cantidad_sugerida INT NOT NULL,
    fecha_generacion DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_reorden_producto FOREIGN KEY (id_producto) REFERENCES productos(id_producto)
) ENGINE=InnoDB;

CREATE TABLE resumen_ventas_diarias (
    fecha_resumen DATE PRIMARY KEY,
    num_ventas    INT NOT NULL DEFAULT 0,
    total_vendido DECIMAL(12,2) NOT NULL DEFAULT 0,
    fecha_calculo DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE productos_ranking (
    posicion     INT NOT NULL,
    id_producto  INT NOT NULL,
    nombre       VARCHAR(200),
    unidades_vendidas INT NOT NULL DEFAULT 0,
    ingresos     DECIMAL(12,2) NOT NULL DEFAULT 0,
    fecha_calculo DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (posicion, fecha_calculo)
) ENGINE=InnoDB;

CREATE TABLE kpis_mensuales (
    anio            INT NOT NULL,
    mes             INT NOT NULL,
    num_ventas      INT NOT NULL DEFAULT 0,
    total_vendido   DECIMAL(12,2) NOT NULL DEFAULT 0,
    nuevos_clientes INT NOT NULL DEFAULT 0,
    ticket_promedio DECIMAL(10,2) NOT NULL DEFAULT 0,
    fecha_calculo   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (anio, mes)
) ENGINE=InnoDB;

CREATE TABLE alertas_sistema (
    id_alerta    INT AUTO_INCREMENT PRIMARY KEY,
    tipo         VARCHAR(50) NOT NULL,
    descripcion  VARCHAR(500),
    fecha_alerta DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE log_tamano_bd (
    id_log        INT AUTO_INCREMENT PRIMARY KEY,
    tamano_mb     DECIMAL(10,2),
    fecha_registro DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE logs_antiguos (
    id_log   INT AUTO_INCREMENT PRIMARY KEY,
    contenido TEXT,
    fecha_log DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- ----------------------------------------------------------------------------
-- DATOS DE EJEMPLO
-- ----------------------------------------------------------------------------

INSERT INTO sucursales (nombre, ciudad, direccion) VALUES
('Sucursal Norte', 'Ciudad de Mexico', 'Av. Reforma 100'),
('Sucursal Centro', 'Guadalajara', 'Av. Juarez 250'),
('Sucursal Sur', 'Monterrey', 'Av. Constitucion 500');

INSERT INTO categorias (nombre, descripcion) VALUES
('General', 'Productos sin categoria asignada'),
('Electronica', 'Dispositivos electronicos y accesorios'),
('Ropa', 'Prendas de vestir para todos los estilos'),
('Hogar', 'Articulos para el hogar y cocina');

INSERT INTO proveedores (nombre, email_contacto, telefono_contacto) VALUES
('Tecnología del Norte SA', 'contacto@tecnorte.mx', '55-1234-5678'),
('Textiles Global SA', 'ventas@textilesglobal.mx', '33-8765-4321'),
('Hogar y Cia SA', 'info@hogarcia.mx', '81-5555-1010'),
('Distribuidora Express SA', 'soporte@dexpress.mx', '55-9999-8888');

INSERT INTO clientes (nombre, apellido, email, contrasena, direccion_envio, ciudad, region, fecha_nacimiento, id_sucursal, id_cliente_referido, fecha_registro) VALUES
('Ana',   'Garcia',  'ana.garcia@mail.com',    SHA2('Clave#Segura2024', 256), 'Calle Flores 12',   'Ciudad de Mexico', 'CDMX',      '1990-04-15', 1, NULL,      '2024-01-10 09:00:00'),
('Luis',  'Martinez','luis.martinez@mail.com', SHA2('Otra#Clave2024', 256),   'Av. Sol 45',        'Guadalajara',      'Jalisco',   '1985-09-23', 2, 1,         '2024-01-25 11:30:00'),
('Maria', 'Lopez',   'maria.lopez@mail.com',   SHA2('Pass#Segura2024', 256),  'Jardin 78',         'Monterrey',        'Nuevo Leon','1992-12-01', 3, NULL,      '2024-02-14 15:20:00'),
('Carlos','Hernandez','carlos.h@mail.com',     SHA2('Mi#Clave2024x', 256),    'Los Alamos 3',      'Ciudad de Mexico', 'CDMX',      '1988-06-30', 1, 1,         '2024-03-05 10:10:00'),
('Sofia', 'Ramirez', 'sofia.ramirez@mail.com', SHA2('Fuerte#2024a', 256),     'Primavera 90',      'Guadalajara',      'Jalisco',   '1995-02-11', 2, 2,         '2024-04-20 14:45:00'),
('Diego', 'Torres',  'diego.torres@mail.com',  SHA2('Segura#2024b', 256),     'Rios 23',           'Monterrey',        'Nuevo Leon','1993-08-19', 3, 3,         '2024-05-30 16:00:00'),
('Valeria','Flores', 'valeria.f@mail.com',     SHA2('Clave#2024cf', 256),     'Montes 56',         'Ciudad de Mexico', 'CDMX',      '1991-01-27', 1, 4,         '2024-07-12 09:40:00'),
('Jorge', 'Vargas',  'jorge.vargas@mail.com',  SHA2('Segura#2024d', 256),     'Lagos 101',         'Guadalajara',      'Jalisco',   '1987-11-05', 2, 5,         '2024-09-01 12:15:00'),
('Paola', 'Cruz',    'paola.cruz@mail.com',    SHA2('Fuerte#2024e', 256),     'Sierra 77',         'Monterrey',        'Nuevo Leon','1996-07-08', 3, 6,         '2024-10-18 17:30:00'),
('Ricardo','Diaz',   'ricardo.diaz@mail.com',  SHA2('Segura#2024f', 256),     'Valles 9',          'Ciudad de Mexico', 'CDMX',      '1984-03-22', 1, 7,         '2025-01-08 08:50:00');

INSERT INTO productos (nombre, descripcion, precio, costo, stock, stock_minimo, sku, peso_kg, ubicacion, id_categoria, id_proveedor, fecha_creacion) VALUES
('Laptop Pro 14',       'Laptop 14 pulgadas 16GB RAM 512GB SSD',      18999.00, 14000.00, 25, 5,  'ELE-LAP-001', 1.800, 'A-01-01', 2, 1, '2024-01-05 08:00:00'),
('Smartphone X200',     'Telefono inteligente pantalla 6.5 pulgadas', 8999.00,  6500.00, 60, 10, 'ELE-CEL-002', 0.350, 'A-01-02', 2, 1, '2024-01-05 08:05:00'),
('Audifonos BT Plus',   'Audifonos inalambricos con cancelacion',     1299.00,   700.00, 80, 15, 'ELE-AUD-003', 0.250, 'A-01-03', 2, 1, '2024-01-06 09:00:00'),
('Monitor 27 4K',       'Monitor 27 pulgadas resolucion 4K',          4999.00,  3500.00, 30, 8,  'ELE-MON-004', 5.500, 'A-02-01', 2, 4, '2024-01-06 09:10:00'),
('Teclado Mecanico RGB','Teclado mecanico switches azules RGB',        1499.00,   900.00, 12, 15, 'ELE-TEC-005', 0.900, 'A-02-02', 2, 4, '2024-02-01 10:00:00'),
('Camiseta Basica M',   'Camiseta algodon talla mediana',               299.00,   120.00, 200, 40, 'ROP-CAM-006', 0.180, 'B-01-01', 3, 2, '2024-02-15 11:00:00'),
('Chamarra Invierno L', 'Chamarra impermeable talla grande',           1899.00,  1100.00, 35, 10, 'ROP-CHA-007', 1.200, 'B-01-02', 3, 2, '2024-02-15 11:10:00'),
('Jeans Clasico 32',    'Pantalon mezclilla corte clasico',             899.00,   450.00, 90, 20, 'ROP-JEA-008', 0.700, 'B-02-01', 3, 2, '2024-03-01 12:00:00'),
('Licuadora 600W',      'Licuadora de cocina 600 watts',               1099.00,   650.00, 40, 10, 'HOG-LIC-009', 2.500, 'C-01-01', 4, 3, '2024-03-20 13:00:00'),
('Juego Sartenes 3Pz',  'Set de sartenes antiadherentes 3 piezas',     1399.00,   800.00,  4,  8, 'HOG-SAR-010', 3.200, 'C-01-02', 4, 3, '2024-04-10 14:00:00'),
('Cafetera Express',    'Cafetera espresso 15 bar',                    2499.00,  1600.00, 18,  6, 'HOG-CAF-011', 3.800, 'C-02-01', 4, 3, '2024-05-05 15:00:00'),
('Cargador USB-C 65W',  'Cargador rapido USB-C 65 watts',               599.00,   300.00, 150, 30, 'ELE-CAR-012', 0.150, 'A-02-03', 2, 4, '2024-06-01 16:00:00');

INSERT INTO ventas (id_cliente, id_sucursal, fecha_venta, estado, total) VALUES
(1, 1, '2024-03-10 10:15:00', 'Entregado',        21597.00),
(2, 2, '2024-03-15 12:00:00', 'Entregado',         1299.00),
(3, 3, '2024-04-02 09:30:00', 'Entregado',        10196.00),
(1, 1, '2024-05-20 18:45:00', 'Entregado',          599.00),
(4, 1, '2024-06-11 11:20:00', 'Entregado',         2397.00),
(5, 2, '2024-07-04 16:10:00', 'Entregado',         1899.00),
(2, 2, '2024-08-19 13:50:00', 'Entregado',          899.00),
(6, 3, '2024-09-25 10:05:00', 'Cancelado',         2499.00),
(7, 1, '2024-11-08 20:30:00', 'Enviado',           7096.00),
(8, 2, '2024-12-15 15:40:00', 'Entregado',         1099.00),
(9, 3, '2025-01-22 09:55:00', 'Procesando',        3696.00),
(10,1, '2025-02-14 19:10:00', 'Pendiente de Pago',  1198.00),
(3, 3, '2025-03-01 14:25:00', 'Enviado',            899.00),
(5, 2, '2025-03-18 11:35:00', 'Procesando',        23998.00);

INSERT INTO detalle_ventas (id_venta, id_producto, cantidad, precio_unitario_congelado) VALUES
(1,  1,  1, 18999.00),
(1,  3,  2,  1299.00),
(2,  3,  1,  1299.00),
(3,  2,  1,  8999.00),
(3, 12,  1,   599.00),
(3,  6,  2,   299.00),
(4, 12,  1,   599.00),
(5,  5,  1,  1499.00),
(5,  6,  1,   299.00),
(5, 12,  1,   599.00),
(6,  7,  1,  1899.00),
(7,  8,  1,   899.00),
(8, 11,  1,  2499.00),
(9,  4,  1,  4999.00),
(9,  6,  1,   299.00),
(9,  8,  2,   899.00),
(10, 9,  1,  1099.00),
(11, 10,  1, 1399.00),
(11, 9,  1,  1099.00),
(11, 6,  1,   299.00),
(11, 8,  1,   899.00),
(12, 6,  1,   299.00),
(12, 8,  1,   899.00),
(13,12,  1,   599.00),
(14, 1,  1, 18999.00),
(14, 4,  1,  4999.00);

-- Sincronizar valores derivados (los triggers aun no existen en 01)
UPDATE clientes c
   SET c.total_gastado = (
       SELECT COALESCE(SUM(d.cantidad * d.precio_unitario_congelado), 0)
         FROM detalle_ventas d
         JOIN ventas v ON v.id_venta = d.id_venta
        WHERE v.id_cliente = c.id_cliente AND v.estado <> 'Cancelado');

UPDATE clientes c
   SET c.fecha_ultimo_pedido = (
       SELECT MAX(v.fecha_venta) FROM ventas v WHERE v.id_cliente = c.id_cliente);

UPDATE clientes c
   SET c.nivel_lealtad = CASE
        WHEN c.total_gastado >= 20000 THEN 'Oro'
        WHEN c.total_gastado >= 5000  THEN 'Plata'
        ELSE 'Bronce'
       END;

INSERT INTO carritos (id_cliente, id_producto, cantidad, fecha_agregado, procesado) VALUES
(1,  5, 1, NOW() - INTERVAL 2 DAY,  0),
(3,  4, 1, NOW() - INTERVAL 4 DAY,  0),
(8,  2, 1, NOW() - INTERVAL 5 DAY,  0),
(4, 11, 2, NOW() - INTERVAL 1 DAY,  0),
(9,  6, 3, NOW() - INTERVAL 96 HOUR, 0);

INSERT INTO visitas_productos (id_producto, id_cliente, fecha_visita) VALUES
(1, 10, NOW() - INTERVAL 3 DAY),
(1, 4,  NOW() - INTERVAL 3 DAY),
(1, 5,  NOW() - INTERVAL 2 DAY),
(2, 10, NOW() - INTERVAL 3 DAY),
(2, 1,  NOW() - INTERVAL 2 DAY),
(2, 6,  NOW() - INTERVAL 1 DAY),
(4, 10, NOW() - INTERVAL 2 DAY),
(4, 2,  NOW() - INTERVAL 2 DAY),
(9, 8,  NOW() - INTERVAL 4 DAY),
(9, 3,  NOW() - INTERVAL 4 DAY),
(9, 5,  NOW() - INTERVAL 2 DAY),
(11, 6, NOW() - INTERVAL 1 DAY);

INSERT INTO promociones (id_producto, descripcion, descuento_pct, fecha_inicio, fecha_fin, activa) VALUES
(2, 'Buen fin electronica', 10.00, '2025-01-01 00:00:00', '2025-01-31 23:59:59', 0),
(6, 'Regreso a clases',     15.00, '2025-03-01 00:00:00', '2025-03-31 23:59:59', 1);

INSERT INTO resenas (id_producto, id_cliente, calificacion, comentario) VALUES
(1, 1, 5, 'Excelente laptop, muy rapida'),
(3, 2, 4, 'Buen sonido, bateria mejorable'),
(2, 3, 5, 'Muy buena camara'),
(6, 5, 3, 'Talla un poco pequena');

INSERT INTO usuarios_sucursales (usuario, id_sucursal) VALUES
('support_user', 1),
('inventario_user', 1);
