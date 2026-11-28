# Business procurement: receipt and invoice matching

Фінальний командний проєкт з курсу Databases (KSE), тема 10.
Процес three-way matching: замовлення (PO) → приймання товару → рахунок постачальника →
зіставлення → рішення «схвалено до оплати» або «виняток».

| | |
| --- | --- |
| Команда | (ім'я), (ім'я), (ім'я) |
| Практична група | (номер) |
| СУБД | PostgreSQL 18.6, pgAdmin 9.17 (Docker Compose) |

## Перший запуск

Потрібні Git і Docker Desktop (запущений). У папці з `compose.yaml`:

```sh
cp .env.example .env
docker compose up -d --wait db pgadmin
docker compose exec -T db psql -X -U student -d procurement -v ON_ERROR_STOP=1 -f /project-sql/health.sql
```

Перший старт створює таблиці (`sql/01_schema.sql`) і завантажує демо-дані (`sql/02_reset.sql`).
Наступні старти зберігають базу.

## Підключення

pgAdmin: `http://127.0.0.1:55053`

- Email: `student@course.local`
- Password: `procurement-pgadmin-password`
- Сервер: **Procurement PostgreSQL**, пароль бази: `procurement-local-password`

DBeaver / DataGrip: host `127.0.0.1`, port `55435`, database `procurement`, user `student`,
password `procurement-local-password`.

## Запуск SQL-файлів

```sh
docker compose exec -T db psql -X -U student -d procurement -f /project-sql/<файл>.sql
```

| Файл | Зміст | Відповідальний |
| --- | --- | --- |
| `01_schema.sql` | Таблиці, ключі, обмеження, тригери, фінальні індекси (автоматично на старті) | усі |
| `02_reset.sql` | Демо-дані (автоматично на старті; вручну — скидання даних) | (ім'я) |
| `02b_generate.sql` | Генератор об'ємних даних для експерименту з індексами | (ім'я) |
| `03_rules_checks.sql` | Порушення кожного бізнес-правила й очікувана помилка | усі |
| `04_process.sql` | Успішний сценарій і помилкові випадки | усі |
| `05_queries.sql` | Бізнес-запити | (ім'я) |
| `06_transaction.sql` | Транзакція: COMMIT і ROLLBACK | (ім'я) |
| `07_indexes.sql` | Плани запитів і експеримент з індексом | (ім'я) |
| `08_concurrency/t1.sql`, `t2.sql` | Кроки двох сесій T1 і T2 (вручну у двох вікнах) | (ім'я) |
| `health.sql` | Перевірка підключення й кількості рядків | — |

Файли 03, 04 і 06 містять навмисні помилки, тому запускаються без `-v ON_ERROR_STOP=1`.

## Скидання, зупинка, повне перестворення

Повернути демо-дані до початкового стану (схема не змінюється):

```sh
docker compose exec -T db psql -X -U student -d procurement -v ON_ERROR_STOP=1 -f /project-sql/02_reset.sql
```

Зупинити зі збереженням даних:

```sh
docker compose stop
```

Після змін у `01_schema.sql` — повне перестворення бази:

```sh
docker compose down -v
docker compose up -d --wait db pgadmin
```

`down -v` видаляє контейнери разом з даними; init-файли виконуються лише на порожній базі.

## Документи

- `docs/er-diagram.png` — ER-діаграма (джерело: `docs/er-diagram.dbml`)
- `docs/CONTRIBUTIONS.md` — таблиця внесків
- `docs/AI_DISCLOSURE.md` — використання AI