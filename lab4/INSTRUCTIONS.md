# Демонстрация в pgAdmin 4

База: marketplace_lab3_demo. Название осталось от предыдущей работы. Схема: marketplace. Все шесть запросов читают одни и те же учебные данные. Открывается lab_4.sql. В Data Output смотри результат, внизу — Total rows.

Если вкладка закрылась: Servers → PostgreSQL 18 → Databases → правой кнопкой на marketplace_lab3_demo → Query Tool. Нажми папку Open File и открой lab_4.sql. Чтобы выполнить одно задание, поставь курсор внутри нужного запроса и нажми Execute query. Если появится окно подтверждения, нажми Continue. Либо выдели блок целиком до точки с запятой и нажми ▶ Execute script.

## Какой запрос показать

1. «Покажи ранги». Первый SELECT, начинается с названия категории и id. Сравни строки 1, 2 и 11 и столбцы rn, rnk, dense_rnk.
2. «Топ-3». Блок WITH ranked. Покажи WHERE r.rn <= 3 и номера 1, 2, 3 в каждой категории.
3. «Накопительный итог». Первый WITH orders_by_day, заканчивается running_total. Сравни 4 и 5 октября.
4. «Доля магазина». Первый WITH sold. Покажи SUM(revenue) OVER (PARTITION BY category_id) и share_pct.
5. «Прирост». Второй WITH orders_by_day, заканчивается next_growth. Покажи 4 и 5 октября в столбце growth.
6. «А без окон?» Последний WITH sold. Покажи category_totals и JOIN по category_id, сравни первые строки с заданием 4.
