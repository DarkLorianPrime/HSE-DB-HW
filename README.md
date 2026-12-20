# VixenFinances

Учебная база данных для учёта личных финансов. Автор работы — Касимов Александр Альбертович, группа ПСАПР-25-2.

[Отчёт Word](docs/report.docx) · [Операционная схема](docs/diagrams/vixenfinances.dbml) · [Схема витрины](docs/diagrams/star-schema.dbml)

## Запуск

Нужен Docker Compose. Скопируйте `.env.example` в `.env` и укажите свой `POSTGRES_PASSWORD`. Для новой базы с настройками по умолчанию:

```sh
docker compose up -d db
docker compose exec -T db pg_isready -U vixenfinances -d vixenfinances
```

После готовности сервера создайте таблицы, загрузите демонстрационные данные и витрину:

```sh
cat sql/schema/0*.sql | docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -1 -f -
docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -f - < sql/seed/01_demo_data.sql
docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -f - < sql/analytics/01_warehouse_schema.sql
docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -f - < sql/analytics/02_etl.sql
```

Запуск отчёта по бюджетам или всех тестов из корня проекта:

```sh
docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -f - < sql/queries/01_budget_analysis.sql

docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -f - < tests/integrity_tests.sql
COPYFILE_DISABLE=1 tar -cf - tests/analytics_tests.sql sql/queries/0*.sql |
  docker compose exec -T db sh -ec '
    tmp=$(mktemp -d)
    trap "rm -r \"$tmp\"" EXIT
    cd "$tmp"
    tar -xf -
    psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -f tests/analytics_tests.sql
  '
docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d vixenfinances -f - < tests/warehouse_tests.sql
```

Остальные отчёты находятся в [sql/queries](sql/queries/) и [sql/analytics](sql/analytics/), сценарии оптимизации — в [sql/optimization](sql/optimization/). В [benchmarks](benchmarks/) сохранены планы и итоговые замеры, использованные в отчёте.

## Как сравнить планы бюджетного отчёта

Команды ниже создают отдельную базу Medium на 100 000 операций. Если такая база уже существует, повторное создание не требуется.

```sh
db=vixenfinances_analytics_medium
docker compose exec -T db createdb -U vixenfinances "$db"
cat sql/schema/0[1-3]_*.sql | docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d "$db" -1 -f -
docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d "$db" -v scale=medium -f - < sql/seed/02_generate_data.sql
docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d "$db" -c 'ANALYZE;'
{ printf 'EXPLAIN (ANALYZE, BUFFERS) '; cat sql/queries/01_budget_analysis.sql; } |
  docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d "$db" -f -
{
  printf 'BEGIN;\n'
  cat sql/schema/04_budget_expense_index.sql
  printf 'ANALYZE transactions;\nEXPLAIN (ANALYZE, BUFFERS) '
  cat sql/optimization/08_budget_range.sql
  printf '\nROLLBACK;\n'
} | docker compose exec -T db psql -Xv ON_ERROR_STOP=1 -U vixenfinances -d "$db" -f -
```
