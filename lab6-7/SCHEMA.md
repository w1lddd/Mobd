# Схема market7 и словарь данных

[Отчёт](README.md) · [Установка](lab_6_7.sql) · [Порядок запуска](INSTRUCTIONS.md)

## Связи таблиц

```mermaid
erDiagram
    users ||--o{ sellers : owns
    users ||--o{ addresses : has
    users ||--o| carts : uses
    users ||--o{ orders : places
    users ||--o{ reviews : writes
    sellers ||--o{ products : lists
    categories |o--o{ categories : contains
    categories ||--o{ products : groups
    products ||--o| stock : has
    products ||--o{ price_history : changes
    products ||--o{ reviews : receives
    carts ||--o{ cart_items : contains
    products ||--o{ cart_items : enters
    orders ||--o{ order_items : includes
    products ||--o{ order_items : sold
    orders ||--o{ payments : paid
    orders ||--o| deliveries : ships
    addresses ||--o{ deliveries : destination
```

Первичный ключ однозначно задаёт строку. Идентификаторы IDENTITY назначает PostgreSQL. Внешний ключ указывает на родительскую запись. Ограничения UNIQUE задают альтернативные ключи. Для состава корзины и заказа ключ состоит из двух столбцов.

## Границы модели

В одном заказе возможны товары разных магазинов и несколько попыток оплаты. Доставка в этой модели одна на заказ. Количество на складе относится к товару в целом. Категории образуют иерархию с запретом прямой ссылки на себя. Произвольные циклы из нескольких категорий отдельно не проверяются.

В третьей нормальной форме реквизиты магазина, покупателя и категории хранятся отдельно. Экран и память описывают один товар, общие для всех товаров признаки вынесены в обычные поля. Выручка и средний рейтинг вычисляются в представлениях. Триггеры защищают принадлежность адреса и стабильность владельцев. Оформление с проверкой остатка выполняется через place_order. Прямые изменения позиций вне этой функции не списывают товар автоматически.

## Словарь

Типы и ограничения получены из системного каталога PostgreSQL после установки. Число строк приведено до демонстрационных изменений. Для временных меток указан тип с часовым поясом, аналитика использует UTC.

### `users` · Пользователи

Строк в учебной базе — 1200.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `full_name` | `text` | Нет | Имя пользователя |
| `email` | `text` | Нет | Адрес электронной почты в нижнем регистре |
| `phone` | `text` | Да | Телефон |
| `created_at` | `timestamp with time zone` | Нет | Время создания записи |

- `CHECK ((btrim(full_name) <> ''::text))`
- `CHECK (((email = lower(btrim(email))) AND (email ~~ '%_@_%._%'::text)))`
- `PRIMARY KEY (id)`
- `UNIQUE (email)`

### `sellers` · Магазины

Строк в учебной базе — 30.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `user_id` | `bigint` | Нет | Пользователь |
| `name` | `text` | Нет | Название |
| `description` | `text` | Да | Описание |
| `created_at` | `timestamp with time zone` | Нет | Время создания записи |

- `CHECK ((btrim(name) <> ''::text))`
- `FOREIGN KEY (user_id) REFERENCES market7.users(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `PRIMARY KEY (id)`

### `categories` · Дерево категорий

Строк в учебной базе — 12.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `parent_id` | `bigint` | Да | Родительская категория, NULL для корня |
| `name` | `text` | Нет | Название |

- `CHECK ((btrim(name) <> ''::text))`
- `CHECK ((parent_id <> id))`
- `FOREIGN KEY (parent_id) REFERENCES market7.categories(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `PRIMARY KEY (id)`
- `UNIQUE (name)`

### `products` · Карточки товаров

Строк в учебной базе — 1600.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `seller_id` | `bigint` | Нет | Магазин, размещающий товар |
| `category_id` | `bigint` | Нет | Категория каталога |
| `title` | `text` | Нет | Название товара |
| `description` | `text` | Да | Описание |
| `price` | `numeric(12,2)` | Нет | Текущая цена в рублях |
| `specs` | `jsonb` | Нет | Объект характеристик категории |
| `is_active` | `boolean` | Нет | Доступность карточки для продажи |
| `created_at` | `timestamp with time zone` | Нет | Время создания записи |

- `CHECK ((btrim(title) <> ''::text))`
- `CHECK (((price > (0)::numeric) AND (price <> 'NaN'::numeric)))`
- `CHECK ((jsonb_typeof(specs) = 'object'::text))`
- `FOREIGN KEY (seller_id) REFERENCES market7.sellers(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `FOREIGN KEY (category_id) REFERENCES market7.categories(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `PRIMARY KEY (id)`

### `stock` · Складские остатки

Строк в учебной базе — 1600.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `product_id` | `bigint` | Нет | Товар |
| `quantity` | `integer` | Нет | Количество единиц |
| `updated_at` | `timestamp with time zone` | Нет | Последнее изменение остатка |

- `CHECK ((quantity >= 0))`
- `FOREIGN KEY (product_id) REFERENCES market7.products(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `PRIMARY KEY (product_id)`

### `carts` · Корзины

Строк в учебной базе — 600.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `user_id` | `bigint` | Нет | Пользователь |
| `created_at` | `timestamp with time zone` | Нет | Время создания записи |

- `FOREIGN KEY (user_id) REFERENCES market7.users(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `PRIMARY KEY (id)`
- `UNIQUE (user_id)`

### `cart_items` · Содержимое корзин

Строк в учебной базе — 1800.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `cart_id` | `bigint` | Нет | Корзина |
| `product_id` | `bigint` | Нет | Товар |
| `quantity` | `integer` | Нет | Количество единиц |

- `CHECK ((quantity > 0))`
- `FOREIGN KEY (cart_id) REFERENCES market7.carts(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `FOREIGN KEY (product_id) REFERENCES market7.products(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `PRIMARY KEY (cart_id, product_id)`

### `orders` · Заказы

Строк в учебной базе — 1200.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `user_id` | `bigint` | Нет | Пользователь |
| `status` | `text` | Нет | Состояние записи |
| `created_at` | `timestamp with time zone` | Нет | Время создания записи |

- `CHECK ((status = ANY (ARRAY['new'::text, 'paid'::text, 'shipped'::text, 'completed'::text, 'cancelled'::text])))`
- `FOREIGN KEY (user_id) REFERENCES market7.users(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `PRIMARY KEY (id)`

### `order_items` · Позиции заказов

Строк в учебной базе — 3600.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `order_id` | `bigint` | Нет | Заказ |
| `product_id` | `bigint` | Нет | Товар |
| `quantity` | `integer` | Нет | Количество единиц |
| `unit_price` | `numeric(12,2)` | Нет | Цена единицы в рублях в момент оформления |

- `CHECK ((quantity > 0))`
- `CHECK (((unit_price > (0)::numeric) AND (unit_price <> 'NaN'::numeric)))`
- `FOREIGN KEY (order_id) REFERENCES market7.orders(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `FOREIGN KEY (product_id) REFERENCES market7.products(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `PRIMARY KEY (order_id, product_id)`

### `payments` · Попытки оплаты

Строк в учебной базе — 1200.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `order_id` | `bigint` | Нет | Заказ |
| `amount` | `numeric(12,2)` | Нет | Сумма попытки оплаты в рублях |
| `status` | `text` | Нет | Состояние записи |
| `paid_at` | `timestamp with time zone` | Да | Время успешной оплаты |
| `created_at` | `timestamp with time zone` | Нет | Время создания записи |

- `CHECK (((amount > (0)::numeric) AND (amount <> 'NaN'::numeric)))`
- `CHECK ((status = ANY (ARRAY['pending'::text, 'succeeded'::text, 'failed'::text])))`
- `CHECK ((((status = 'succeeded'::text) AND (paid_at IS NOT NULL) AND (paid_at >= created_at)) OR ((status = ANY (ARRAY['pending'::text, 'failed'::text])) AND (paid_at IS NULL))))`
- `FOREIGN KEY (order_id) REFERENCES market7.orders(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `PRIMARY KEY (id)`

### `reviews` · Отзывы

Строк в учебной базе — 720.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `user_id` | `bigint` | Нет | Пользователь |
| `product_id` | `bigint` | Нет | Товар |
| `score` | `smallint` | Нет | Оценка от 1 до 5 |
| `comment` | `text` | Да | Текст отзыва |
| `created_at` | `timestamp with time zone` | Нет | Время создания записи |

- `CHECK (((score >= 1) AND (score <= 5)))`
- `FOREIGN KEY (user_id) REFERENCES market7.users(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `FOREIGN KEY (product_id) REFERENCES market7.products(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `PRIMARY KEY (id)`
- `UNIQUE (user_id, product_id)`

### `addresses` · Адреса пользователей

Строк в учебной базе — 1200.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `user_id` | `bigint` | Нет | Пользователь |
| `city` | `text` | Нет | Город |
| `street` | `text` | Нет | Улица |
| `house` | `text` | Нет | Дом с возможным корпусом |
| `apartment` | `text` | Да | Квартира |
| `postal_code` | `character varying(6)` | Да | Почтовый индекс из шести цифр |

- `CHECK ((btrim(city) <> ''::text))`
- `CHECK ((btrim(street) <> ''::text))`
- `CHECK ((btrim(house) <> ''::text))`
- `CHECK (((postal_code)::text ~ '^[0-9]{6}$'::text))`
- `FOREIGN KEY (user_id) REFERENCES market7.users(id) ON UPDATE RESTRICT ON DELETE CASCADE`
- `PRIMARY KEY (id)`

### `deliveries` · Доставки

Строк в учебной базе — 1200.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `order_id` | `bigint` | Нет | Заказ |
| `address_id` | `bigint` | Нет | Адрес доставки |
| `status` | `text` | Нет | Состояние записи |
| `tracking_number` | `text` | Да | Номер отправления |
| `delivery_date` | `timestamp with time zone` | Да | Момент вручения |

- `CHECK ((status = ANY (ARRAY['pending'::text, 'shipped'::text, 'delivered'::text, 'cancelled'::text])))`
- `CHECK ((btrim(tracking_number) <> ''::text))`
- `CHECK ((((status = 'delivered'::text) AND (delivery_date IS NOT NULL)) OR ((status = ANY (ARRAY['pending'::text, 'shipped'::text, 'cancelled'::text])) AND (delivery_date IS NULL))))`
- `FOREIGN KEY (order_id) REFERENCES market7.orders(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `FOREIGN KEY (address_id) REFERENCES market7.addresses(id) ON UPDATE RESTRICT ON DELETE RESTRICT`
- `PRIMARY KEY (id)`
- `UNIQUE (order_id)`
- `UNIQUE (tracking_number)`

### `price_history` · История изменения цены

Строк в учебной базе — 0.

| Поле | Тип | NULL допустим | Назначение |
| --- | --- | --- | --- |
| `id` | `bigint IDENTITY` | Нет | Идентификатор записи |
| `product_id` | `bigint` | Нет | Товар |
| `old_price` | `numeric(12,2)` | Нет | Цена до изменения в рублях |
| `new_price` | `numeric(12,2)` | Нет | Цена после изменения в рублях |
| `changed_at` | `timestamp with time zone` | Нет | Время изменения |
| `changed_by` | `text` | Нет | Роль PostgreSQL, выполнившая изменение |

- `CHECK ((new_price <> old_price))`
- `FOREIGN KEY (product_id) REFERENCES market7.products(id) ON DELETE RESTRICT`
- `PRIMARY KEY (id)`

## Аналитические представления

| Имя | Одна строка | Показатели |
| --- | --- | --- |
| seller_sales | Продавец с завершёнными продажами | Число уникальных заказов, проданные единицы и выручка |
| daily_sales | День создания завершённых заказов в UTC | Число заказов и выручка за день |
| product_ratings | Товар | Число отзывов и средняя оценка с округлением до сотых |

В seller_sales один заказ с товарами двух магазинов учитывается у обоих. Складывать число заказов по продавцам для подсчёта заказов всей площадки нельзя. Суммы позиций при этом не пересекаются.

## Функции и триггеры

- `place_order(bigint, bigint[], integer[])` возвращает ID заказа. При нехватке товара выдаёт P5001.
- `seller_revenue_period(bigint, date, date)` возвращает выручку магазина за период от первой даты включительно до второй исключительно.
- `trg_price_history` вызывает log_price_change при фактической смене цены.
- `trg_delivery_owner` вызывает check_delivery_owner перед записью заказа и адреса в доставку. Ошибка P7001 означает несовпадение владельца.
- `trg_order_owner`, `trg_address_owner`, `trg_product_seller` вызывают keep_owner при попытке изменить владельца. Код ошибки P7002.
