# Base de datos de Oykos

Este repositorio **solo** contiene la base de datos PostgreSQL de Oykos con datos de prueba.
La API (NestJS) está en el repositorio `oykos-back`.

## Requisitos
- Docker Desktop (o Docker Engine + Docker Compose)

## Levantar la base de datos
```bash
docker compose up -d
```
La primera vez se crean todas las tablas (`db/init.sql`) y se cargan los datos iniciales.
También se crea la red de Docker `oykos_net`, que usa el contenedor de la API.

### Migraciones
`init.sql` solo corre cuando la base se crea por primera vez. Para que una base que ya
existía quede al día, el servicio `migrate` (contenedor `oykos_db_migrate`) aplica todos los
archivos de `db/migrations/` en orden **cada vez** que se corre `docker compose up -d`, y
luego termina. Las migraciones son idempotentes, así que no pasa nada si se aplican varias veces.

```bash
docker logs oykos_db_migrate   # debe terminar con "Migraciones al día"
```

Para agregar un cambio al esquema: actualizar `db/init.sql` (bases nuevas) y crear
`db/migrations/00N_descripcion.sql` con `IF NOT EXISTS` (bases existentes).

## Datos de conexión
| Dato       | Valor       |
|------------|-------------|
| Host       | localhost   |
| Puerto     | 5433        |
| Usuario    | oykos       |
| Contraseña | oykos123    |
| Base       | oykos_db    |

(Se usa el puerto 5433 para no chocar con un PostgreSQL que ya tengan instalado.)

## Usuarios de prueba
Todos con la contraseña `Oykos-Demo-2026!`

| Correo              | Rol   | Datos                                              |
|---------------------|-------|----------------------------------------------------|
| admin@oykos.co      | admin | Puede ver y modificar todo                         |
| lucas@oykos.co      | user  | Casa Chapinero (servicios, facturas, vehículo, impuestos, alertas, incidente) y Apto Usaquén |
| gabriela@oykos.co   | user  | Casa Envigado (para probar que un usuario no ve lo de otro) |

## Tablas
| Tabla                    | Para qué                                                        |
|--------------------------|-----------------------------------------------------------------|
| `users`                  | Cuentas; la contraseña se guarda como hash scrypt               |
| `refresh_tokens`         | Hash de cada refresh token, su familia y si ya se usó           |
| `revoked_token_families` | Familias revocadas (logout, reuso detectado, cambio de clave)   |
| `households`             | Hogares de cada usuario                                         |
| `services`               | Servicios públicos de un hogar (`UNIQUE(household, type, provider)`) |
| `invoices`               | Facturas (`UNIQUE(service, period)`: no se puede registrar el mismo recibo dos veces) |
| `vehicles`, `vehicle_expenses` | Vehículos del hogar y sus gastos                          |
| `taxes`                  | Predial y valorización (sobre un hogar) y vehicular (sobre un vehículo) |
| `alert_rules`, `notifications` | Umbrales de consumo/valor y las alertas que generan        |
| `incidents`, `incident_logs`   | Reclamos a las empresas y su bitácora de estados           |
| `recovery_requests`      | Solicitudes de recuperación de cuenta que revisa un admin (solo se guarda el hash del código) |
| `admin_audit_log`        | Bitácora de las acciones de los admins (suspender, reactivar, borrar, aprobar o rechazar recuperaciones) |

Las reglas que deben cumplirse siempre también están en la base: `CHECK` de rangos y
estados, llaves foráneas con `ON DELETE CASCADE` y restricciones `UNIQUE`. Si el código
fallara, la base rechaza el dato y la API responde 409 o 400, nunca 500.

## Comandos útiles
```bash
docker compose ps          # ver si está corriendo
docker compose logs -f     # ver logs
docker compose down        # apagar (los datos se conservan)
docker compose down -v     # apagar y BORRAR datos (al subir de nuevo se recargan los iniciales)
docker exec -it oykos_db psql -U oykos -d oykos_db   # consola SQL
```
