-- Имена, адреса и контактные данные в этом наборе вымышлены.
-- Цветы: схема, учебные данные, роли, отчёты и доставка.
-- На чистом учебном экземпляре выполните в базе postgres:
-- CREATE DATABASE cvety WITH TEMPLATE template0 ENCODING 'UTF8';
-- Затем откройте Query Tool для базы cvety и выполните этот файл целиком от роли postgres.

BEGIN;
DO $$
BEGIN
    IF pg_catalog.current_database() <> 'cvety' THEN
        RAISE EXCEPTION 'Требуется новая учебная база cvety';
    END IF;
    IF pg_catalog.to_regclass('public.goroda') IS NOT NULL
       OR pg_catalog.to_regnamespace('cvety_ops') IS NOT NULL
       OR EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname IN (
           'cvety_admin', 'cvety_analitik', 'cvety_menedzher', 'cvety_florist',
           'cvety_prodavec', 'cvety_internal'
       )) THEN
        RAISE EXCEPTION 'Требуется пустая учебная база в отдельном экземпляре без ролей проекта';
    END IF;
END;
$$;


DO $$
BEGIN
    IF current_database() <> 'cvety' THEN
        RAISE EXCEPTION 'Требуется база cvety';
    END IF;
END;
$$;
SET LOCAL search_path = public;

CREATE TABLE goroda (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nazvanie text NOT NULL UNIQUE CHECK (btrim(nazvanie) <> '')
);
CREATE TABLE magaziny (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nazvanie text NOT NULL UNIQUE,
    gorod_id integer NOT NULL REFERENCES goroda(id),
    adres text NOT NULL,
    indeks varchar(6) NOT NULL CHECK (indeks ~ '^[0-9]{6}$'),
    telefon text NOT NULL UNIQUE CHECK (telefon ~ '^\+7[0-9]{10}$'),
    UNIQUE (gorod_id, adres)
);
CREATE TABLE sotrudniki (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    fio text NOT NULL CHECK (btrim(fio) <> ''),
    dolzhnost text NOT NULL,
    telefon text NOT NULL UNIQUE CHECK (telefon ~ '^\+7[0-9]{10}$'),
    data_rozhdeniya date NOT NULL,
    data_nachala_stazha date NOT NULL,
    zarplata numeric(10,2) NOT NULL CHECK (zarplata > 0),
    opisanie text NOT NULL DEFAULT '',
    gorod_id integer NOT NULL REFERENCES goroda(id),
    login name CONSTRAINT sotrudniki_login_key UNIQUE,
    CHECK (data_nachala_stazha >= data_rozhdeniya + interval '16 years')
);
CREATE TABLE mesta_raboty (
    sotrudnik_id integer NOT NULL REFERENCES sotrudniki(id),
    magazin_id integer NOT NULL REFERENCES magaziny(id),
    PRIMARY KEY (sotrudnik_id, magazin_id)
);
CREATE TABLE kategorii (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nazvanie text NOT NULL UNIQUE
);
CREATE TABLE tovary (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nazvanie text NOT NULL UNIQUE,
    kategoriya_id integer NOT NULL REFERENCES kategorii(id),
    vremya_sborki_min integer NOT NULL CHECK (vremya_sborki_min BETWEEN 1 AND 480)
);
CREATE TABLE assortiment (
    magazin_id integer NOT NULL REFERENCES magaziny(id),
    tovar_id integer NOT NULL REFERENCES tovary(id),
    cena numeric(10,2) NOT NULL CHECK (cena > 0),
    v_prodazhe boolean NOT NULL DEFAULT true,
    PRIMARY KEY (magazin_id, tovar_id)
);
CREATE TABLE materialy (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nazvanie text NOT NULL UNIQUE,
    vid text NOT NULL CHECK (vid IN ('Цветы','Зелень','Упаковка','Ленты','Флористические материалы')),
    edinica text NOT NULL CHECK (edinica IN ('шт.','м','лист','блок'))
);
CREATE TABLE postavshiki (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nazvanie text NOT NULL UNIQUE,
    telefon text NOT NULL UNIQUE CHECK (telefon ~ '^\+7[0-9]{10}$'),
    email text NOT NULL UNIQUE CHECK (email LIKE '%_@_%._%')
);
CREATE TABLE partii (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    magazin_id integer NOT NULL REFERENCES magaziny(id),
    material_id integer NOT NULL REFERENCES materialy(id),
    postavshik_id integer NOT NULL REFERENCES postavshiki(id),
    nomer_partii text NOT NULL,
    data_postavki date NOT NULL,
    goden_do date,
    ostatok numeric(10,2) NOT NULL CHECK (ostatok >= 0),
    cena_zakupki numeric(10,2) NOT NULL CHECK (cena_zakupki > 0),
    UNIQUE (magazin_id, postavshik_id, nomer_partii, material_id),
    CHECK (goden_do IS NULL OR goden_do >= data_postavki)
);
CREATE TABLE sostav (
    tovar_id integer NOT NULL REFERENCES tovary(id),
    material_id integer NOT NULL REFERENCES materialy(id),
    kolichestvo numeric(10,2) NOT NULL CHECK (kolichestvo > 0),
    PRIMARY KEY (tovar_id, material_id)
);
CREATE TABLE klienty (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    fio text NOT NULL CHECK (btrim(fio) <> ''),
    telefon text NOT NULL UNIQUE CHECK (telefon ~ '^\+7[0-9]{10}$')
);
CREATE TABLE zakazy (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    klient_id integer NOT NULL REFERENCES klienty(id),
    magazin_id integer NOT NULL REFERENCES magaziny(id),
    data_zakaza timestamptz NOT NULL,
    data_polucheniya timestamptz NOT NULL,
    status text NOT NULL CHECK (status IN ('Новый','В сборке','Готов','Завершён','Отменён')),
    sposob_polucheniya text NOT NULL CHECK (sposob_polucheniya IN ('Самовывоз','Доставка')),
    adres_dostavki text,
    pozhelaniya text NOT NULL DEFAULT '',
    zavershen_v timestamptz,
    nachalo_sborki timestamptz,
    okonchanie_sborki timestamptz,
    CHECK (nachalo_sborki IS NULL OR nachalo_sborki >= data_zakaza),
    CHECK (okonchanie_sborki IS NULL OR
           (nachalo_sborki IS NOT NULL AND okonchanie_sborki >= nachalo_sborki)),
    CONSTRAINT zakazy_zavershenie_po_vremeni CHECK (zavershen_v IS NULL OR zavershen_v >= data_zakaza),
    CHECK (data_polucheniya >= data_zakaza),
    CHECK ((sposob_polucheniya = 'Самовывоз' AND adres_dostavki IS NULL)
        OR (sposob_polucheniya = 'Доставка' AND adres_dostavki IS NOT NULL AND btrim(adres_dostavki) <> ''))
);
CREATE TABLE ocenki_klientov (
    zakaz_id integer PRIMARY KEY REFERENCES zakazy(id),
    ocenka integer NOT NULL CHECK (ocenka BETWEEN 1 AND 5),
    data_ocenki timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE pozicii_zakaza (
    zakaz_id integer NOT NULL REFERENCES zakazy(id),
    tovar_id integer NOT NULL REFERENCES tovary(id),
    kolichestvo integer NOT NULL CHECK (kolichestvo > 0),
    cena_prodazhi numeric(10,2) NOT NULL CHECK (cena_prodazhi > 0),
    PRIMARY KEY (zakaz_id, tovar_id)
);

CREATE TABLE klienty_magaziny (
    klient_id integer NOT NULL REFERENCES public.klienty(id),
    magazin_id integer NOT NULL REFERENCES public.magaziny(id),
    PRIMARY KEY (klient_id, magazin_id)
);
CREATE TABLE sotrudniki_zakazy (
    zakaz_id integer NOT NULL REFERENCES public.zakazy(id),
    sotrudnik_id integer NOT NULL REFERENCES public.sotrudniki(id),
    PRIMARY KEY (zakaz_id, sotrudnik_id)
);
CREATE TABLE spisaniya (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    partiya_id integer NOT NULL REFERENCES public.partii(id),
    zakaz_id integer REFERENCES public.zakazy(id),
    kolichestvo numeric(10,2) NOT NULL CHECK (kolichestvo > 0 AND kolichestvo <> 'NaN'),
    data_spisaniya timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    prichina text NOT NULL CHECK (prichina IN ('Сборка', 'Брак', 'Просрочка')),
    CHECK (prichina <> 'Сборка' OR zakaz_id IS NOT NULL)
);
CREATE TABLE zayavki_na_zakupku (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sotrudnik_id integer NOT NULL REFERENCES public.sotrudniki(id),
    magazin_id integer NOT NULL REFERENCES public.magaziny(id),
    material_id integer NOT NULL REFERENCES public.materialy(id),
    kolichestvo numeric(10,2) NOT NULL CHECK (kolichestvo > 0 AND kolichestvo <> 'NaN'),
    data_zayavki timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status text NOT NULL DEFAULT 'Новая'
        CHECK (status IN ('Новая', 'Одобрена', 'Отклонена', 'Выполнена'))
);

CREATE FUNCTION public.proverit_gorod_naznacheniya() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    gorod_sotrudnika integer;
    gorod_magazina integer;
BEGIN
    UPDATE public.sotrudniki SET gorod_id = gorod_id
    WHERE id = NEW.sotrudnik_id RETURNING gorod_id INTO gorod_sotrudnika;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Сотрудник % не существует', NEW.sotrudnik_id USING ERRCODE = '23503';
    END IF;
    UPDATE public.magaziny SET gorod_id = gorod_id
    WHERE id = NEW.magazin_id RETURNING gorod_id INTO gorod_magazina;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Магазин % не существует', NEW.magazin_id USING ERRCODE = '23503';
    END IF;
    IF gorod_sotrudnika <> gorod_magazina THEN
        RAISE EXCEPTION 'Сотрудник может работать только в магазине своего города'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.proverit_gorod_sotrudnika() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.mesta_raboty r JOIN public.magaziny m ON m.id = r.magazin_id
        WHERE r.sotrudnik_id = NEW.id AND m.gorod_id <> NEW.gorod_id
    ) THEN
        RAISE EXCEPTION 'Новый рабочий город сотрудника не совпадает с городом его магазина'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.proverit_gorod_magazina() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.mesta_raboty r JOIN public.sotrudniki s ON s.id = r.sotrudnik_id
        WHERE r.magazin_id = NEW.id AND s.gorod_id <> NEW.gorod_id
    ) THEN
        RAISE EXCEPTION 'Новый город магазина не совпадает с рабочим городом сотрудника'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER gorod_naznacheniya
BEFORE INSERT OR UPDATE OF sotrudnik_id, magazin_id ON public.mesta_raboty
FOR EACH ROW EXECUTE FUNCTION public.proverit_gorod_naznacheniya();
CREATE TRIGGER gorod_sotrudnika
AFTER UPDATE OF gorod_id ON public.sotrudniki
FOR EACH ROW WHEN (OLD.gorod_id IS DISTINCT FROM NEW.gorod_id)
EXECUTE FUNCTION public.proverit_gorod_sotrudnika();
CREATE TRIGGER gorod_magazina
AFTER UPDATE OF gorod_id ON public.magaziny
FOR EACH ROW WHEN (OLD.gorod_id IS DISTINCT FROM NEW.gorod_id)
EXECUTE FUNCTION public.proverit_gorod_magazina();

CREATE FUNCTION public.proverit_tovar_magazina(
    p_magazin_id integer, p_tovar_id integer, p_novaya_prodazha boolean
) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    prodazha_razreshena boolean;
BEGIN
    UPDATE public.assortiment SET v_prodazhe = v_prodazhe
    WHERE magazin_id = p_magazin_id AND tovar_id = p_tovar_id
    RETURNING v_prodazhe INTO prodazha_razreshena;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Товар % отсутствует в ассортименте магазина %', p_tovar_id, p_magazin_id
            USING ERRCODE = '23503';
    END IF;
    IF p_novaya_prodazha AND NOT prodazha_razreshena THEN
        RAISE EXCEPTION 'Товар % снят с продажи в магазине %', p_tovar_id, p_magazin_id
            USING ERRCODE = '23514';
    END IF;
END;
$$;

CREATE FUNCTION public.proverit_poziciyu_zakaza() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    magazin integer;
    status_zakaza text;
    novaya_prodazha boolean := true;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.zakaz_id = OLD.zakaz_id AND NEW.tovar_id = OLD.tovar_id THEN
            IF NEW.kolichestvo = OLD.kolichestvo THEN
                RETURN NEW;
            END IF;
            novaya_prodazha := NEW.kolichestvo > OLD.kolichestvo;
        END IF;
    END IF;

    UPDATE public.zakazy SET magazin_id = magazin_id
    WHERE id = NEW.zakaz_id RETURNING magazin_id, status INTO magazin, status_zakaza;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ % не существует', NEW.zakaz_id USING ERRCODE = '23503';
    END IF;
    IF TG_OP = 'UPDATE' THEN
        IF NEW.kolichestvo IS DISTINCT FROM OLD.kolichestvo AND status_zakaza <> 'Новый' THEN
            RAISE EXCEPTION 'Количество можно изменить только в новом заказе' USING ERRCODE = '23514';
        END IF;
    END IF;
    PERFORM public.proverit_tovar_magazina(magazin, NEW.tovar_id, novaya_prodazha);
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.proverit_magazin_zakaza() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    tovar integer;
BEGIN
    FOR tovar IN
        SELECT tovar_id FROM public.pozicii_zakaza WHERE zakaz_id = NEW.id ORDER BY tovar_id
    LOOP
        PERFORM public.proverit_tovar_magazina(NEW.magazin_id, tovar, true);
    END LOOP;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.sohranit_ispolzovannyi_assortiment() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.magazin_id = OLD.magazin_id AND NEW.tovar_id = OLD.tovar_id THEN
            RETURN NULL;
        END IF;
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.zakazy z JOIN public.pozicii_zakaza p ON p.zakaz_id = z.id
        WHERE z.magazin_id = OLD.magazin_id AND p.tovar_id = OLD.tovar_id
    ) THEN
        RAISE EXCEPTION 'Пара магазина и товара используется в заказах. Используйте флаг продажи'
            USING ERRCODE = '23503';
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER poziciya_zakaza
BEFORE INSERT OR UPDATE OF zakaz_id, tovar_id, kolichestvo ON public.pozicii_zakaza
FOR EACH ROW EXECUTE FUNCTION public.proverit_poziciyu_zakaza();
CREATE TRIGGER magazin_zakaza
AFTER UPDATE OF magazin_id ON public.zakazy
FOR EACH ROW WHEN (OLD.magazin_id IS DISTINCT FROM NEW.magazin_id)
EXECUTE FUNCTION public.proverit_magazin_zakaza();
CREATE TRIGGER ispolzovannyi_assortiment
AFTER DELETE OR UPDATE OF magazin_id, tovar_id ON public.assortiment
FOR EACH ROW EXECUTE FUNCTION public.sohranit_ispolzovannyi_assortiment();

REVOKE EXECUTE ON FUNCTION public.proverit_gorod_naznacheniya(),
    public.proverit_gorod_sotrudnika(), public.proverit_gorod_magazina(),
    public.proverit_tovar_magazina(integer, integer, boolean), public.proverit_poziciyu_zakaza(),
    public.proverit_magazin_zakaza(), public.sohranit_ispolzovannyi_assortiment() FROM PUBLIC;

CREATE VIEW dostupnost AS
SELECT a.magazin_id, a.tovar_id,
       a.v_prodazhe AND EXISTS (SELECT 1 FROM sostav s WHERE s.tovar_id = a.tovar_id)
       AND NOT EXISTS (
           SELECT 1 FROM sostav s
           WHERE s.tovar_id = a.tovar_id AND s.kolichestvo > COALESCE((
               SELECT sum(p.ostatok) FROM partii p
               WHERE p.magazin_id = a.magazin_id AND p.material_id = s.material_id
                 AND p.data_postavki <= CURRENT_DATE
                 AND (p.goden_do IS NULL OR p.goden_do >= CURRENT_DATE)
           ), 0)
       ) AS dostupen
FROM assortiment a;

DO $$
BEGIN
    IF current_database() <> 'cvety' THEN
        RAISE EXCEPTION 'Требуется база cvety';
    END IF;
END;
$$;
SET LOCAL search_path = public;
SET LOCAL TIME ZONE 'Europe/Moscow';
INSERT INTO goroda(nazvanie) VALUES ('Москва'),('Тула'),('Калуга');
INSERT INTO magaziny(nazvanie,gorod_id,adres,indeks,telefon)
SELECT 'Учебный магазин ' || n, gorod_id, 'Учебный адрес магазина ' || n, '000000',
       '+7000000' || lpad(n::text,4,'0')
FROM (VALUES (1,1),(2,1),(3,1),(4,2),(5,2),(6,3)) AS demo(n,gorod_id)
ORDER BY n;
INSERT INTO sotrudniki(fio,dolzhnost,telefon,data_rozhdeniya,data_nachala_stazha,zarplata,opisanie,gorod_id)
SELECT 'Учебный сотрудник ' || n, dolzhnost, '+7000000' || lpad((100+n)::text,4,'0'),
       DATE '1990-01-01' + n*127, DATE '2018-01-01' + n*61, 50000 + n*3000, 'Учебная запись', gorod_id
FROM (VALUES (1,'Флорист',1),(2,'Менеджер',1),(3,'Продавец',1),(4,'Флорист',1),(5,'Продавец',1),
             (6,'Менеджер',2),(7,'Флорист',2),(8,'Продавец',2),(9,'Менеджер',3),(10,'Флорист',3))
     AS demo(n,dolzhnost,gorod_id)
ORDER BY n;
INSERT INTO mesta_raboty VALUES (1,1),(1,2),(2,1),(2,3),(3,1),(4,2),(4,3),(5,3),(6,4),(6,5),(7,4),(8,5),(7,5),(9,6),(10,6);
INSERT INTO kategorii(nazvanie) VALUES ('Монобукеты'),('Авторские букеты'),('Свадебные букеты'),('Композиции');
INSERT INTO tovary(nazvanie,kategoriya_id,vremya_sborki_min)
SELECT (ARRAY['Монобукет','Авторский букет','Свадебный букет','Композиция'])[k] || ' «' || n || '»',
       k, 10 + k*10 + (ord%4)*5
FROM generate_series(1,4) k
CROSS JOIN unnest(ARRAY['Нежное утро','Тёплый октябрь','Белое облако','Розовый рассвет','Солнечный день',
 'Лесная прогулка','Тихий вечер','Первая встреча','Летний сад','Осенняя акварель',
 'Вишнёвый закат','Свежий ветер','Лунный свет','Медовый аромат','Весенний ручей',
 'Сиреневый туман','Алый бархат','Северное сияние','Садовая история','Утренний иней',
 'Персиковый чай','Малиновый звон','Золотой лист','Морской бриз','Тёплая встреча']) WITH ORDINALITY AS names(n,ord)
ORDER BY k,ord;
INSERT INTO assortiment(magazin_id,tovar_id,cena)
SELECT m.id,t.id,1600 + t.kategoriya_id*650 + ((t.id-1)%25+1)*75
FROM magaziny m CROSS JOIN tovary t WHERE (t.id+m.id)%5<>0;
INSERT INTO materialy(nazvanie,vid,edinica)
SELECT n || ' ' || h || ' см','Цветы','шт.'
FROM unnest(ARRAY['Роза белая','Роза красная','Роза розовая','Роза персиковая','Роза кустовая белая',
 'Роза кустовая розовая','Хризантема белая','Хризантема жёлтая','Хризантема сиреневая','Гвоздика белая',
 'Гвоздика красная','Гвоздика розовая','Эустома белая','Эустома розовая','Эустома лиловая',
 'Гербера красная','Гербера оранжевая','Гербера жёлтая','Альстромерия белая','Альстромерия розовая',
 'Лилия белая','Лилия розовая','Ирис синий','Статица фиолетовая','Гипсофила белая']) WITH ORDINALITY AS flowers(n,i)
CROSS JOIN unnest(ARRAY[50,60]) h ORDER BY i,h;
INSERT INTO materialy(nazvanie,vid,edinica)
SELECT n,'Зелень','шт.' FROM unnest(ARRAY['Эвкалипт цинерея','Эвкалипт парвифолия','Рускус итальянский',
 'Рускус израильский','Салал','Писташ','Аспарагус','Папоротник','Берграсс','Аралия']) n;
INSERT INTO materialy(nazvanie,vid,edinica)
SELECT base || ' ' || color,'Упаковка','лист'
FROM unnest(ARRAY['Бумага матовая','Плёнка флористическая']) WITH ORDINALITY AS b(base,i)
CROSS JOIN unnest(ARRAY['белая','розовая','кремовая','сиреневая','зелёная','персиковая','голубая','бордовая','серая','прозрачная']) WITH ORDINALITY AS c(color,j)
ORDER BY i,j;
INSERT INTO materialy(nazvanie,vid,edinica)
SELECT 'Лента атласная ' || n,'Ленты','м'
FROM unnest(ARRAY['белая','розовая','кремовая','сиреневая','зелёная','персиковая','голубая','бордовая','красная','золотистая']) n;
INSERT INTO materialy(nazvanie,vid,edinica)
SELECT n,'Флористические материалы','шт.' FROM unnest(ARRAY['Корзина малая','Корзина средняя',
 'Коробка круглая белая','Коробка круглая розовая','Коробка квадратная','Кашпо керамическое',
 'Губка флористическая','Пробирка для цветов','Держатель букета','Основа для композиции']) n;
INSERT INTO postavshiki(nazvanie,telefon,email)
SELECT 'Учебный поставщик ' || n, '+7000000' || lpad((200+n)::text,4,'0'),
       'supplier-' || n || '@example.invalid'
FROM generate_series(1,12) AS demo(n)
ORDER BY n;
INSERT INTO sostav(tovar_id,material_id,kolichestvo)
SELECT id,(id-1)%50+1,CASE WHEN kategoriya_id=1 THEN 15 ELSE 9 END FROM tovary
UNION ALL SELECT id,51+(id-1)%10,3 FROM tovary
UNION ALL SELECT id,61+(id-1)%20,2 FROM tovary
UNION ALL SELECT id,81+(id-1)%10,1.5 FROM tovary
UNION ALL SELECT id,91+(id-1)%10,1 FROM tovary WHERE kategoriya_id=4;
INSERT INTO partii(magazin_id,material_id,postavshik_id,nomer_partii,data_postavki,goden_do,ostatok,cena_zakupki)
SELECT m.id,r.id,(r.id-1)%12+1,'УЧЕБНАЯ-'||b,
       CASE WHEN b = 0 THEN CURRENT_DATE - 8
            WHEN r.id % 9 = 0 THEN CURRENT_DATE + 1
            ELSE CURRENT_DATE - 1 END,
       CASE WHEN r.vid NOT IN ('Цветы','Зелень') THEN NULL
            WHEN b = 0 THEN CURRENT_DATE - 2
            WHEN r.id % 9 = 0 THEN CURRENT_DATE + 4
            WHEN r.id % 7 = 0 THEN CURRENT_DATE
            ELSE CURRENT_DATE + 3 END,
       CASE WHEN r.id%17=0 THEN 0 WHEN r.id%13=0 THEN b ELSE 40+(r.id*m.id+b*7)%160 END,
       CASE WHEN r.vid='Цветы' THEN 65+(r.id%15)*10 WHEN r.vid='Зелень' THEN 45
            WHEN r.vid='Упаковка' THEN 30 WHEN r.vid='Ленты' THEN 15 ELSE 140 END
FROM magaziny m CROSS JOIN materialy r CROSS JOIN generate_series(0,1) b;
INSERT INTO klienty(fio,telefon)
SELECT 'Учебный клиент ' || n, '+7000000' || lpad((300+n)::text,4,'0')
FROM generate_series(1,120) AS demo(n)
ORDER BY n;

WITH nomera AS (
    SELECT n, (n - 1) % 6 + 1 AS magazin_id, (n - 1) / 6 AS ryad
    FROM generate_series(1, 120) AS nomer(n)
), zakazy_dlya_zagruzki AS (
    SELECT n, magazin_id, ryad,
           CASE WHEN ryad < 12 THEN 'Завершён'
                WHEN ryad < 14 THEN 'Отменён'
                WHEN ryad < 16 THEN 'Новый'
                WHEN ryad < 18 THEN 'В сборке'
                ELSE 'Готов' END AS status,
           CASE WHEN ryad < 14 THEN CURRENT_DATE - 20 + ryad + TIME '10:00'
                ELSE CURRENT_DATE + TIME '09:00' END AS oformlen,
           ryad % 3 = 0 AS dostavka
    FROM nomera
)
INSERT INTO zakazy(klient_id,magazin_id,data_zakaza,data_polucheniya,status,sposob_polucheniya,adres_dostavki,pozhelaniya,zavershen_v)
SELECT (n - 1) % 110 + 1, magazin_id, oformlen,
       oformlen + interval '4 hours', status,
       CASE WHEN dostavka THEN 'Доставка' ELSE 'Самовывоз' END,
       CASE WHEN dostavka THEN 'Учебный адрес доставки ' || n END,
       CASE ryad % 3 WHEN 0 THEN 'Приложить открытку'
                     WHEN 1 THEN 'В пастельных тонах' ELSE '' END,
       CASE WHEN status = 'Завершён' THEN oformlen + interval '4 hours 15 minutes' END
FROM zakazy_dlya_zagruzki ORDER BY n;

UPDATE zakazy
SET nachalo_sborki = data_zakaza + interval '15 minutes',
    okonchanie_sborki = CASE WHEN status IN ('Готов','Завершён')
                            THEN data_zakaza + interval '1 hour' END
WHERE status IN ('В сборке','Готов','Завершён');

INSERT INTO pozicii_zakaza(zakaz_id,tovar_id,kolichestvo,cena_prodazhi)
SELECT z.id, a.tovar_id, 1 + (z.id + a.tovar_id) % 3, a.cena
FROM zakazy z
CROSS JOIN LATERAL (
    SELECT tovar_id, cena
    FROM assortiment
    WHERE magazin_id = z.magazin_id AND v_prodazhe
    ORDER BY tovar_id < z.id, tovar_id
    LIMIT 1 + z.id % 3
) a;

INSERT INTO klienty_magaziny(klient_id,magazin_id)
SELECT DISTINCT klient_id,magazin_id FROM zakazy;
INSERT INTO klienty_magaziny(klient_id,magazin_id)
SELECT id, (id - 1) % 6 + 1 FROM klienty WHERE id > 110;

INSERT INTO sotrudniki_zakazy(zakaz_id,sotrudnik_id)
SELECT z.id, min(s.id)
FROM zakazy z
JOIN mesta_raboty r ON r.magazin_id = z.magazin_id
JOIN sotrudniki s ON s.id = r.sotrudnik_id AND s.dolzhnost = 'Флорист'
WHERE z.status = 'Завершён'
GROUP BY z.id;

INSERT INTO sotrudniki_zakazy(zakaz_id,sotrudnik_id) VALUES (2,4);
INSERT INTO zayavki_na_zakupku(sotrudnik_id,magazin_id,material_id,kolichestvo)
VALUES (1,1,1,25), (4,2,3,15), (7,4,51,20);

UPDATE assortiment SET v_prodazhe = false
WHERE (magazin_id + tovar_id) % 11 = 0;

DO $$
BEGIN
    IF current_database() <> 'cvety' THEN
        RAISE EXCEPTION 'Требуется база cvety';
    END IF;
END;
$$;
SET LOCAL search_path = public;
CREATE ROLE cvety_admin NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE cvety_analitik NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE cvety_menedzher NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE cvety_florist NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE cvety_prodavec NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;

REVOKE ALL ON DATABASE cvety FROM PUBLIC;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;
GRANT CONNECT ON DATABASE cvety TO cvety_admin,cvety_analitik,cvety_menedzher,cvety_florist,cvety_prodavec;
GRANT USAGE ON SCHEMA public TO cvety_admin,cvety_analitik,cvety_menedzher,cvety_florist,cvety_prodavec;
GRANT cvety_analitik,cvety_menedzher,cvety_florist,cvety_prodavec TO cvety_admin
    WITH ADMIN TRUE, INHERIT FALSE, SET FALSE;

DO $$
BEGIN
    IF current_database() <> 'cvety' OR to_regclass('public.spisaniya') IS NULL
       OR to_regclass('public.klienty_magaziny') IS NULL THEN
        RAISE EXCEPTION 'Требуется база cvety со схемой этапа №2';
    END IF;
END;
$$;
SET LOCAL search_path = pg_catalog, public;
ALTER TABLE public.assortiment ADD CONSTRAINT assortiment_konechnaya_cena CHECK (cena <> 'NaN');
ALTER TABLE public.sostav ADD CONSTRAINT sostav_konechnoe_kolichestvo CHECK (kolichestvo <> 'NaN');
ALTER TABLE public.partii ADD CONSTRAINT partii_konechnye_chisla
    CHECK (ostatok <> 'NaN' AND cena_zakupki <> 'NaN');
ALTER TABLE public.pozicii_zakaza ADD CONSTRAINT pozicii_konechnaya_cena CHECK (cena_prodazhi <> 'NaN');
CREATE ROLE cvety_internal NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE SCHEMA cvety_ops AUTHORIZATION cvety_internal;
REVOKE ALL ON SCHEMA cvety_ops FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE cvety_internal REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM cvety_admin, cvety_analitik, cvety_menedzher, cvety_prodavec, cvety_florist;
REVOKE SELECT (id, magazin_id, data_zakaza, data_polucheniya, status, pozhelaniya)
    ON public.zakazy FROM cvety_florist;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM cvety_admin, cvety_analitik, cvety_menedzher, cvety_prodavec, cvety_florist;
GRANT USAGE ON SCHEMA public TO cvety_internal;
GRANT USAGE ON SCHEMA cvety_ops TO cvety_admin, cvety_analitik, cvety_menedzher, cvety_prodavec, cvety_florist;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO cvety_admin, cvety_analitik;
GRANT SELECT ON public.goroda, public.magaziny, public.kategorii, public.tovary,
    public.assortiment, public.dostupnost TO cvety_menedzher, cvety_prodavec, cvety_florist;
GRANT SELECT ON public.materialy, public.postavshiki, public.sostav, public.partii TO cvety_menedzher, cvety_florist;
GRANT SELECT ON public.zakazy, public.klienty, public.klienty_magaziny TO cvety_menedzher, cvety_prodavec;
GRANT SELECT ON public.pozicii_zakaza TO cvety_menedzher, cvety_prodavec, cvety_florist;
GRANT SELECT (id, magazin_id, data_zakaza, data_polucheniya, status, pozhelaniya, zavershen_v, nachalo_sborki, okonchanie_sborki)
    ON public.zakazy TO cvety_florist;
GRANT SELECT ON public.mesta_raboty, public.sotrudniki_zakazy, public.spisaniya TO cvety_menedzher;
GRANT SELECT (id, fio, dolzhnost) ON public.sotrudniki TO cvety_menedzher;
GRANT SELECT ON public.zayavki_na_zakupku TO cvety_menedzher, cvety_florist;
GRANT INSERT, UPDATE, DELETE ON public.goroda, public.magaziny, public.sotrudniki,
    public.mesta_raboty, public.kategorii, public.tovary, public.assortiment,
    public.materialy, public.postavshiki, public.sostav TO cvety_admin;
GRANT UPDATE (fio, telefon) ON public.klienty TO cvety_admin;
GRANT INSERT, UPDATE, DELETE ON public.ocenki_klientov TO cvety_admin;
GRANT USAGE ON SEQUENCE public.goroda_id_seq, public.magaziny_id_seq, public.sotrudniki_id_seq,
    public.kategorii_id_seq, public.tovary_id_seq, public.materialy_id_seq,
    public.postavshiki_id_seq TO cvety_admin;

GRANT SELECT ON public.sotrudniki, public.mesta_raboty, public.magaziny, public.assortiment,
    public.klienty, public.klienty_magaziny, public.zakazy, public.pozicii_zakaza,
    public.tovary, public.sostav, public.partii, public.sotrudniki_zakazy, public.spisaniya,
    public.zayavki_na_zakupku TO cvety_internal;
GRANT UPDATE (gorod_id) ON public.sotrudniki, public.magaziny TO cvety_internal;
GRANT UPDATE (sotrudnik_id) ON public.mesta_raboty TO cvety_internal;
GRANT UPDATE (v_prodazhe) ON public.assortiment TO cvety_internal;
GRANT INSERT ON public.klienty, public.klienty_magaziny, public.partii, public.spisaniya,
    public.zayavki_na_zakupku TO cvety_internal;
GRANT UPDATE (ostatok, goden_do) ON public.partii TO cvety_internal;
GRANT UPDATE (status) ON public.zayavki_na_zakupku TO cvety_internal;
GRANT INSERT, DELETE ON public.zakazy, public.pozicii_zakaza, public.sotrudniki_zakazy TO cvety_internal;
GRANT UPDATE (magazin_id, data_polucheniya, sposob_polucheniya, adres_dostavki, pozhelaniya, status, zavershen_v, nachalo_sborki, okonchanie_sborki)
    ON public.zakazy TO cvety_internal;
GRANT UPDATE (tovar_id, kolichestvo) ON public.pozicii_zakaza TO cvety_internal;
GRANT USAGE ON SEQUENCE public.klienty_id_seq, public.partii_id_seq, public.spisaniya_id_seq,
    public.zayavki_na_zakupku_id_seq, public.zakazy_id_seq TO cvety_internal;

ALTER FUNCTION public.proverit_gorod_naznacheniya() OWNER TO cvety_internal;
ALTER FUNCTION public.proverit_gorod_sotrudnika() OWNER TO cvety_internal;
ALTER FUNCTION public.proverit_gorod_magazina() OWNER TO cvety_internal;
ALTER FUNCTION public.proverit_tovar_magazina(integer, integer, boolean) OWNER TO cvety_internal;
ALTER FUNCTION public.proverit_poziciyu_zakaza() OWNER TO cvety_internal;
ALTER FUNCTION public.proverit_magazin_zakaza() OWNER TO cvety_internal;
ALTER FUNCTION public.sohranit_ispolzovannyi_assortiment() OWNER TO cvety_internal;

SET LOCAL ROLE cvety_internal;
CREATE FUNCTION cvety_ops.moi_magazin(p_magazin integer) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.sotrudniki s JOIN public.mesta_raboty r ON r.sotrudnik_id = s.id
        WHERE s.login = session_user AND r.magazin_id = p_magazin
    )
$$;

CREATE FUNCTION cvety_ops.proverit_magazin(p_magazin integer) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF pg_has_role(session_user, 'cvety_admin', 'USAGE') THEN
        RETURN;
    END IF;
    PERFORM 1
    FROM public.sotrudniki s JOIN public.mesta_raboty r ON r.sotrudnik_id = s.id
    WHERE s.login = session_user AND r.magazin_id = p_magazin
    FOR SHARE OF s, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Нет доступа к магазину' USING ERRCODE = '42501';
    END IF;
END;
$$;
RESET ROLE;

DO $$
DECLARE
    imya text;
BEGIN
    FOREACH imya IN ARRAY ARRAY['magaziny','sotrudniki','mesta_raboty','assortiment','partii','zakazy',
        'pozicii_zakaza','klienty','klienty_magaziny','sotrudniki_zakazy','spisaniya','zayavki_na_zakupku','ocenki_klientov']
    LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', imya);
        EXECUTE format('CREATE POLICY setevoye_chtenie ON public.%I FOR SELECT TO cvety_admin, cvety_analitik USING (true)', imya);
        EXECUTE format('CREATE POLICY vnutrennie_operacii ON public.%I TO cvety_internal USING (true) WITH CHECK (true)', imya);
    END LOOP;
    FOREACH imya IN ARRAY ARRAY['magaziny','sotrudniki','mesta_raboty','assortiment','klienty','ocenki_klientov']
    LOOP
        EXECUTE format('CREATE POLICY upravlenie_spravochnikom ON public.%I TO cvety_admin USING (true) WITH CHECK (true)', imya);
    END LOOP;
END;
$$;

GRANT EXECUTE ON FUNCTION cvety_ops.moi_magazin(integer) TO cvety_menedzher, cvety_prodavec, cvety_florist;
CREATE POLICY svoi_magaziny ON public.magaziny FOR SELECT TO cvety_menedzher, cvety_prodavec, cvety_florist
    USING (cvety_ops.moi_magazin(id));
CREATE POLICY svoi_mesta ON public.mesta_raboty FOR SELECT TO cvety_menedzher
    USING (cvety_ops.moi_magazin(magazin_id));
CREATE POLICY svoi_sotrudniki ON public.sotrudniki FOR SELECT TO cvety_menedzher
    USING (EXISTS (SELECT 1 FROM public.mesta_raboty r WHERE r.sotrudnik_id = sotrudniki.id));
CREATE POLICY svoi_assortiment ON public.assortiment FOR SELECT TO cvety_menedzher, cvety_prodavec, cvety_florist
    USING (cvety_ops.moi_magazin(magazin_id));
CREATE POLICY svoi_partii ON public.partii FOR SELECT TO cvety_menedzher, cvety_florist
    USING (cvety_ops.moi_magazin(magazin_id));
CREATE POLICY svoi_zakazy ON public.zakazy FOR SELECT TO cvety_menedzher, cvety_prodavec
    USING (cvety_ops.moi_magazin(magazin_id));
CREATE POLICY zakazy_dlya_sborki ON public.zakazy FOR SELECT TO cvety_florist
    USING (cvety_ops.moi_magazin(magazin_id) AND status IN ('Новый','В сборке','Готов'));
CREATE POLICY svoi_pozicii ON public.pozicii_zakaza FOR SELECT TO cvety_menedzher, cvety_prodavec, cvety_florist
    USING (EXISTS (SELECT 1 FROM public.zakazy z WHERE z.id = zakaz_id));
CREATE POLICY svoi_registracii ON public.klienty_magaziny FOR SELECT TO cvety_menedzher, cvety_prodavec
    USING (cvety_ops.moi_magazin(magazin_id));
CREATE POLICY svoi_klienty ON public.klienty FOR SELECT TO cvety_menedzher, cvety_prodavec
    USING (EXISTS (SELECT 1 FROM public.klienty_magaziny r WHERE r.klient_id = klienty.id));
CREATE POLICY svoi_naznacheniya ON public.sotrudniki_zakazy FOR SELECT TO cvety_menedzher
    USING (EXISTS (SELECT 1 FROM public.zakazy z WHERE z.id = zakaz_id));
CREATE POLICY svoi_spisaniya ON public.spisaniya FOR SELECT TO cvety_menedzher
    USING (EXISTS (SELECT 1 FROM public.partii p WHERE p.id = partiya_id));
CREATE POLICY zayavki_magazina ON public.zayavki_na_zakupku FOR SELECT TO cvety_menedzher
    USING (cvety_ops.moi_magazin(magazin_id));

SET LOCAL ROLE cvety_internal;
CREATE FUNCTION cvety_ops.moi_sotrudnik(p_sotrudnik integer) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
    SELECT EXISTS (SELECT 1 FROM public.sotrudniki WHERE id = p_sotrudnik AND login = session_user)
$$;
RESET ROLE;
GRANT EXECUTE ON FUNCTION cvety_ops.moi_sotrudnik(integer) TO cvety_florist;
CREATE POLICY lichnye_zayavki ON public.zayavki_na_zakupku FOR SELECT TO cvety_florist
    USING (cvety_ops.moi_magazin(magazin_id) AND cvety_ops.moi_sotrudnik(sotrudnik_id));

CREATE OR REPLACE VIEW public.dostupnost WITH (security_barrier = true) AS
SELECT a.magazin_id, a.tovar_id,
       a.v_prodazhe AND EXISTS (SELECT 1 FROM public.sostav s WHERE s.tovar_id = a.tovar_id)
       AND NOT EXISTS (
           SELECT 1 FROM public.sostav s
           WHERE s.tovar_id = a.tovar_id AND s.kolichestvo > COALESCE((
               SELECT sum(p.ostatok) FROM public.partii p
               WHERE p.magazin_id = a.magazin_id AND p.material_id = s.material_id
                 AND p.data_postavki <= (CURRENT_TIMESTAMP AT TIME ZONE 'Europe/Moscow')::date
                 AND (p.goden_do IS NULL OR p.goden_do >= (CURRENT_TIMESTAMP AT TIME ZONE 'Europe/Moscow')::date)
           ), 0)
       ) AS dostupen
FROM public.assortiment a
WHERE pg_has_role(session_user, 'cvety_admin', 'USAGE')
   OR pg_has_role(session_user, 'cvety_analitik', 'USAGE')
   OR EXISTS (SELECT 1 FROM pg_roles WHERE rolname = session_user AND rolsuper)
   OR cvety_ops.moi_magazin(a.magazin_id);
ALTER VIEW public.dostupnost OWNER TO cvety_internal;
GRANT EXECUTE ON FUNCTION cvety_ops.moi_magazin(integer) TO cvety_admin, cvety_analitik;

SET LOCAL ROLE cvety_internal;

CREATE FUNCTION cvety_ops.oformit_klienta(p_magazin integer, p_fio text, p_telefon text) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    klient integer;
BEGIN
    PERFORM cvety_ops.proverit_magazin(p_magazin);
    SELECT id INTO klient FROM public.klienty WHERE telefon = p_telefon;
    IF NOT FOUND THEN
        INSERT INTO public.klienty(fio, telefon) VALUES (p_fio, p_telefon)
        ON CONFLICT (telefon) DO NOTHING RETURNING id INTO klient;
        IF NOT FOUND THEN
            SELECT id INTO STRICT klient FROM public.klienty WHERE telefon = p_telefon;
        END IF;
    END IF;
    INSERT INTO public.klienty_magaziny VALUES (klient, p_magazin) ON CONFLICT DO NOTHING;
    RETURN klient;
END;
$$;

CREATE FUNCTION cvety_ops.sozdat_zakaz(p_klient integer, p_magazin integer,
    p_poluchenie timestamptz, p_sposob text, p_adres text, p_pozhelaniya text DEFAULT '') RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    zakaz integer;
BEGIN
    PERFORM cvety_ops.proverit_magazin(p_magazin);
    IF NOT EXISTS (SELECT 1 FROM public.klienty_magaziny
                   WHERE klient_id = p_klient AND magazin_id = p_magazin) THEN
        RAISE EXCEPTION 'Клиент не оформлен в магазине' USING ERRCODE = '23503';
    END IF;
    INSERT INTO public.zakazy(klient_id, magazin_id, data_zakaza, data_polucheniya,
                              sposob_polucheniya, adres_dostavki, pozhelaniya, status)
    VALUES (p_klient, p_magazin, statement_timestamp(), p_poluchenie, p_sposob, p_adres, p_pozhelaniya, 'Новый')
    RETURNING id INTO zakaz;
    RETURN zakaz;
END;
$$;

CREATE FUNCTION cvety_ops.zakaz_dlya_zapisi(p_zakaz integer) RETURNS public.zakazy
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    zakaz public.zakazy%ROWTYPE;
BEGIN
    SELECT * INTO zakaz FROM public.zakazy WHERE id = p_zakaz;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ недоступен' USING ERRCODE = '42501';
    END IF;
    PERFORM cvety_ops.proverit_magazin(zakaz.magazin_id);
    SELECT * INTO zakaz FROM public.zakazy WHERE id = p_zakaz FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ недоступен' USING ERRCODE = '42501';
    END IF;
    RETURN zakaz;
END;
$$;

CREATE FUNCTION cvety_ops.izmenit_poluchenie(p_zakaz integer, p_poluchenie timestamptz,
    p_sposob text, p_adres text, p_pozhelaniya text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF (cvety_ops.zakaz_dlya_zapisi(p_zakaz)).status <> 'Новый' THEN
        RAISE EXCEPTION 'Редактировать можно только новый заказ' USING ERRCODE = '23514';
    END IF;
    UPDATE public.zakazy
    SET data_polucheniya = p_poluchenie, sposob_polucheniya = p_sposob,
        adres_dostavki = p_adres, pozhelaniya = p_pozhelaniya
    WHERE id = p_zakaz;
END;
$$;

CREATE FUNCTION cvety_ops.ustanovit_poziciyu(p_zakaz integer, p_tovar integer, p_kolichestvo integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    cena_tovara numeric;
BEGIN
    IF (cvety_ops.zakaz_dlya_zapisi(p_zakaz)).status <> 'Новый' THEN
        RAISE EXCEPTION 'Позиции можно менять только в новом заказе' USING ERRCODE = '23514';
    END IF;
    IF p_kolichestvo IS NULL OR p_kolichestvo < 0 THEN
        RAISE EXCEPTION 'Укажите неотрицательное количество' USING ERRCODE = '23514';
    ELSIF p_kolichestvo = 0 THEN
        UPDATE public.zakazy SET status = status WHERE id = p_zakaz;
        DELETE FROM public.pozicii_zakaza WHERE zakaz_id = p_zakaz AND tovar_id = p_tovar;
        RETURN;
    END IF;
    UPDATE public.pozicii_zakaza SET kolichestvo = p_kolichestvo
    WHERE zakaz_id = p_zakaz AND tovar_id = p_tovar;
    IF NOT FOUND THEN
        SELECT a.cena INTO cena_tovara
        FROM public.assortiment a JOIN public.zakazy z ON z.magazin_id = a.magazin_id
        WHERE z.id = p_zakaz AND a.tovar_id = p_tovar;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Товар отсутствует в ассортименте магазина заказа' USING ERRCODE = '23503';
        END IF;
        INSERT INTO public.pozicii_zakaza VALUES (p_zakaz, p_tovar, p_kolichestvo, cena_tovara);
    END IF;
END;
$$;

CREATE FUNCTION cvety_ops.naznachit_florista(p_zakaz integer, p_sotrudnik integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    zakaz public.zakazy%ROWTYPE;
BEGIN
    zakaz := cvety_ops.zakaz_dlya_zapisi(p_zakaz);
    IF zakaz.status NOT IN ('Новый','В сборке') THEN
        RAISE EXCEPTION 'Назначение допустимо для нового заказа или заказа в сборке' USING ERRCODE = '23514';
    END IF;
    PERFORM 1 FROM public.sotrudniki s JOIN public.mesta_raboty r ON r.sotrudnik_id = s.id
    WHERE s.id = p_sotrudnik AND s.dolzhnost = 'Флорист' AND r.magazin_id = zakaz.magazin_id
    FOR SHARE OF s, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Флорист не работает в магазине заказа' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.sotrudniki_zakazy VALUES (p_zakaz, p_sotrudnik);
    UPDATE public.zakazy SET status = status WHERE id = p_zakaz;
END;
$$;

CREATE FUNCTION cvety_ops.udalit_chernovik(p_zakaz integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF (cvety_ops.zakaz_dlya_zapisi(p_zakaz)).status <> 'Новый'
       OR EXISTS (SELECT 1 FROM public.sotrudniki_zakazy WHERE zakaz_id = p_zakaz)
       OR EXISTS (SELECT 1 FROM public.spisaniya WHERE zakaz_id = p_zakaz) THEN
        RAISE EXCEPTION 'Удалить можно только черновик без назначений и списаний' USING ERRCODE = '23514';
    END IF;
    DELETE FROM public.pozicii_zakaza WHERE zakaz_id = p_zakaz;
    DELETE FROM public.zakazy WHERE id = p_zakaz;
END;
$$;

CREATE FUNCTION cvety_ops.zablokirovat_sklad(p_magazin integer) RETURNS void
LANGUAGE sql SET search_path = pg_catalog, pg_temp AS $$
    UPDATE public.magaziny SET gorod_id = gorod_id WHERE id = p_magazin
$$;

CREATE PROCEDURE cvety_ops.spisat_sostav(p_zakaz integer, p_magazin integer)
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    trebovanie record;
    partiya record;
    nuzhno numeric;
    spisano numeric;
    segodnya date := (statement_timestamp() AT TIME ZONE 'Europe/Moscow')::date;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.pozicii_zakaza WHERE zakaz_id = p_zakaz) THEN
        RAISE EXCEPTION 'Заказ без позиций нельзя собрать' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (SELECT 1 FROM public.spisaniya WHERE zakaz_id = p_zakaz AND prichina = 'Сборка') THEN
        RAISE EXCEPTION 'Материалы заказа уже списаны' USING ERRCODE = '23514';
    END IF;
    PERFORM cvety_ops.zablokirovat_sklad(p_magazin);
    FOR trebovanie IN
        SELECT s.material_id, sum(s.kolichestvo * p.kolichestvo) AS kolichestvo
        FROM public.pozicii_zakaza p LEFT JOIN public.sostav s ON s.tovar_id = p.tovar_id
        WHERE p.zakaz_id = p_zakaz
        GROUP BY s.material_id ORDER BY s.material_id NULLS FIRST
    LOOP
        IF trebovanie.material_id IS NULL THEN
            RAISE EXCEPTION 'У товара отсутствует состав' USING ERRCODE = '23514';
        END IF;
        nuzhno := trebovanie.kolichestvo;
        FOR partiya IN
            SELECT id, ostatok FROM public.partii
            WHERE magazin_id = p_magazin AND material_id = trebovanie.material_id
              AND data_postavki <= segodnya AND (goden_do IS NULL OR goden_do >= segodnya)
              AND ostatok > 0
            ORDER BY goden_do NULLS LAST, data_postavki, id
            FOR UPDATE
        LOOP
            spisano := least(nuzhno, partiya.ostatok);
            UPDATE public.partii SET ostatok = ostatok - spisano WHERE id = partiya.id;
            INSERT INTO public.spisaniya(partiya_id, zakaz_id, kolichestvo, prichina)
            VALUES (partiya.id, p_zakaz, spisano, 'Сборка');
            nuzhno := nuzhno - spisano;
            EXIT WHEN nuzhno = 0;
        END LOOP;
        IF nuzhno > 0 THEN
            RAISE EXCEPTION 'Недостаточно материала %, не хватает %', trebovanie.material_id, nuzhno
                USING ERRCODE = '23514';
        END IF;
    END LOOP;
END;
$$;

CREATE PROCEDURE cvety_ops.smenit_status(p_zakaz integer, p_status text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    zakaz public.zakazy%ROWTYPE;
    upravlyaet boolean := pg_has_role(session_user, 'cvety_admin', 'USAGE')
        OR pg_has_role(session_user, 'cvety_menedzher', 'USAGE');
    prodaet boolean := pg_has_role(session_user, 'cvety_prodavec', 'USAGE');
BEGIN
    zakaz := cvety_ops.zakaz_dlya_zapisi(p_zakaz);
    IF zakaz.status = 'Новый' AND p_status = 'В сборке' AND upravlyaet THEN
        PERFORM 1 FROM public.sotrudniki_zakazy n
        JOIN public.sotrudniki s ON s.id = n.sotrudnik_id
        JOIN public.mesta_raboty r ON r.sotrudnik_id = s.id
        WHERE n.zakaz_id = p_zakaz AND r.magazin_id = zakaz.magazin_id AND s.dolzhnost = 'Флорист'
        ORDER BY s.id LIMIT 1 FOR SHARE OF s, r;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Перед сборкой назначьте флориста магазина' USING ERRCODE = '23514';
        END IF;
        CALL cvety_ops.spisat_sostav(p_zakaz, zakaz.magazin_id);
    ELSIF zakaz.status = 'В сборке' AND p_status = 'Готов' AND
        (upravlyaet OR (pg_has_role(session_user, 'cvety_florist', 'USAGE') AND EXISTS (
            SELECT 1 FROM public.sotrudniki_zakazy n JOIN public.sotrudniki s ON s.id = n.sotrudnik_id
            WHERE n.zakaz_id = p_zakaz AND s.login = session_user AND s.dolzhnost = 'Флорист'))) THEN
        IF NOT upravlyaet AND NOT EXISTS (
            SELECT 1 FROM public.spisaniya WHERE zakaz_id = p_zakaz AND prichina = 'Сборка'
        ) THEN
            RAISE EXCEPTION 'Старый заказ без истории расхода должен проверить менеджер' USING ERRCODE = '23514';
        END IF;
    ELSIF zakaz.status = 'Готов' AND p_status = 'Завершён' AND (upravlyaet OR prodaet) THEN
        IF NOT EXISTS (SELECT 1 FROM public.pozicii_zakaza WHERE zakaz_id = p_zakaz) THEN
            RAISE EXCEPTION 'Заказ без позиций нельзя завершить' USING ERRCODE = '23514';
        END IF;
        IF NOT upravlyaet AND NOT EXISTS (
            SELECT 1 FROM public.spisaniya WHERE zakaz_id = p_zakaz AND prichina = 'Сборка'
        ) THEN
            RAISE EXCEPTION 'Старый заказ без истории расхода должен проверить менеджер' USING ERRCODE = '23514';
        END IF;
    ELSIF zakaz.status IN ('Новый','В сборке','Готов') AND p_status = 'Отменён' AND upravlyaet THEN
        NULL;
    ELSE
        RAISE EXCEPTION 'Переход статуса не разрешён' USING ERRCODE = '23514';
    END IF;
    UPDATE public.zakazy SET status = p_status,
        nachalo_sborki = CASE WHEN p_status = 'В сборке' THEN clock_timestamp() ELSE nachalo_sborki END,
        okonchanie_sborki = CASE WHEN p_status = 'Готов' THEN clock_timestamp() ELSE okonchanie_sborki END,
        zavershen_v = CASE WHEN p_status = 'Завершён' THEN clock_timestamp() ELSE zavershen_v END
    WHERE id = p_zakaz;
END;
$$;

CREATE FUNCTION cvety_ops.prinyat_partiyu(p_magazin integer, p_material integer, p_postavshik integer,
    p_nomer text, p_postavka date, p_goden_do date, p_ostatok numeric, p_cena numeric) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    partiya integer;
BEGIN
    PERFORM cvety_ops.proverit_magazin(p_magazin);
    IF p_ostatok IS NULL OR p_cena IS NULL OR p_ostatok <= 0 OR p_cena <= 0
       OR p_ostatok >= 'Infinity'::numeric OR p_cena >= 'Infinity'::numeric
       OR round(p_ostatok, 2) <= 0 OR round(p_cena, 2) <= 0 THEN
        RAISE EXCEPTION 'Укажите положительный остаток и цену партии' USING ERRCODE = '23514';
    END IF;
    PERFORM cvety_ops.zablokirovat_sklad(p_magazin);
    INSERT INTO public.partii(magazin_id, material_id, postavshik_id, nomer_partii, data_postavki, goden_do, ostatok, cena_zakupki)
    VALUES (p_magazin, p_material, p_postavshik, p_nomer, p_postavka, p_goden_do, p_ostatok, p_cena)
    RETURNING id INTO partiya;
    RETURN partiya;
END;
$$;

CREATE FUNCTION cvety_ops.utochnit_srok_partii(p_partiya integer, p_goden_do date) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    magazin integer;
BEGIN
    SELECT magazin_id INTO magazin FROM public.partii WHERE id = p_partiya;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Партия недоступна' USING ERRCODE = '42501';
    END IF;
    PERFORM cvety_ops.proverit_magazin(magazin);
    PERFORM cvety_ops.zablokirovat_sklad(magazin);
    IF EXISTS (SELECT 1 FROM public.spisaniya WHERE partiya_id = p_partiya) THEN
        RAISE EXCEPTION 'Срок партии с историей списаний менять нельзя' USING ERRCODE = '23514';
    END IF;
    UPDATE public.partii SET goden_do = p_goden_do WHERE id = p_partiya;
END;
$$;

CREATE FUNCTION cvety_ops.spisat_partiyu(p_partiya integer, p_kolichestvo numeric, p_prichina text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    magazin integer;
BEGIN
    SELECT magazin_id INTO magazin FROM public.partii WHERE id = p_partiya;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Партия недоступна' USING ERRCODE = '42501';
    END IF;
    PERFORM cvety_ops.proverit_magazin(magazin);
    IF p_kolichestvo IS NULL OR p_kolichestvo <= 0 OR p_kolichestvo >= 'Infinity'::numeric
       OR round(p_kolichestvo, 2) <> p_kolichestvo OR p_prichina IS NULL
       OR p_prichina NOT IN ('Брак','Просрочка') THEN
        RAISE EXCEPTION 'Укажите допустимое количество и причину списания' USING ERRCODE = '23514';
    END IF;
    PERFORM cvety_ops.zablokirovat_sklad(magazin);
    UPDATE public.partii SET ostatok = ostatok - p_kolichestvo
    WHERE id = p_partiya AND ostatok >= p_kolichestvo
      AND data_postavki <= (statement_timestamp() AT TIME ZONE 'Europe/Moscow')::date
      AND (p_prichina = 'Брак' OR goden_do < (statement_timestamp() AT TIME ZONE 'Europe/Moscow')::date);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Партия ещё не поступила, недостаточно материала или срок годности ещё не закончился' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.spisaniya(partiya_id, kolichestvo, prichina)
    VALUES (p_partiya, p_kolichestvo, p_prichina);
END;
$$;

CREATE FUNCTION cvety_ops.sozdat_zayavku(p_magazin integer, p_material integer, p_kolichestvo numeric) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    avtor integer;
    zayavka integer;
BEGIN
    PERFORM cvety_ops.proverit_magazin(p_magazin);
    SELECT id INTO avtor FROM public.sotrudniki WHERE login = session_user;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'К учётной записи не привязан сотрудник' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.zayavki_na_zakupku(sotrudnik_id, magazin_id, material_id, kolichestvo)
    VALUES (avtor, p_magazin, p_material, p_kolichestvo)
    RETURNING id INTO zayavka;
    RETURN zayavka;
END;
$$;

CREATE FUNCTION cvety_ops.obrabotat_zayavku(p_zayavka integer, p_status text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    magazin integer;
BEGIN
    SELECT magazin_id INTO magazin FROM public.zayavki_na_zakupku WHERE id = p_zayavka;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заявка недоступна' USING ERRCODE = '42501';
    END IF;
    PERFORM cvety_ops.proverit_magazin(magazin);
    UPDATE public.zayavki_na_zakupku SET status = p_status
    WHERE id = p_zayavka AND ((status = 'Новая' AND p_status IN ('Одобрена','Отклонена'))
                          OR (status = 'Одобрена' AND p_status = 'Выполнена'));
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Переход статуса заявки не разрешён' USING ERRCODE = '23514';
    END IF;
END;
$$;

RESET ROLE;
GRANT EXECUTE ON FUNCTION cvety_ops.oformit_klienta(integer,text,text),
    cvety_ops.sozdat_zakaz(integer,integer,timestamptz,text,text,text),
    cvety_ops.izmenit_poluchenie(integer,timestamptz,text,text,text),
    cvety_ops.ustanovit_poziciyu(integer,integer,integer)
    TO cvety_admin, cvety_menedzher, cvety_prodavec;
GRANT EXECUTE ON FUNCTION cvety_ops.naznachit_florista(integer,integer), cvety_ops.udalit_chernovik(integer),
    cvety_ops.prinyat_partiyu(integer,integer,integer,text,date,date,numeric,numeric),
    cvety_ops.utochnit_srok_partii(integer,date), cvety_ops.spisat_partiyu(integer,numeric,text),
    cvety_ops.obrabotat_zayavku(integer,text) TO cvety_admin, cvety_menedzher;
GRANT EXECUTE ON PROCEDURE cvety_ops.smenit_status(integer,text)
    TO cvety_admin, cvety_menedzher, cvety_prodavec, cvety_florist;
GRANT EXECUTE ON FUNCTION cvety_ops.sozdat_zayavku(integer,integer,numeric) TO cvety_florist;

CREATE VIEW public.otchet_magaziny WITH (security_invoker = true) AS
SELECT m.id AS magazin_id, m.nazvanie AS magazin, g.nazvanie AS gorod,
       count(DISTINCT z.id) AS zakazov,
       coalesce(sum(p.kolichestvo * p.cena_prodazhi), 0) AS vyruchka
FROM public.magaziny m JOIN public.goroda g ON g.id = m.gorod_id
LEFT JOIN public.zakazy z ON z.magazin_id = m.id AND z.status = 'Завершён'
LEFT JOIN public.pozicii_zakaza p ON p.zakaz_id = z.id
GROUP BY m.id, g.nazvanie;

CREATE VIEW public.otchet_set WITH (security_invoker = true) AS
SELECT coalesce(sum(zakazov), 0)::bigint AS zakazov,
       coalesce(sum(vyruchka), 0) AS vyruchka
FROM public.otchet_magaziny;

CREATE VIEW public.otchet_tovary WITH (security_invoker = true) AS
SELECT t.id AS tovar_id, t.nazvanie AS tovar, k.nazvanie AS kategoriya,
       sum(p.kolichestvo) AS prodano, count(*) AS zakazov,
       sum(p.kolichestvo * p.cena_prodazhi) AS vyruchka
FROM public.zakazy z JOIN public.pozicii_zakaza p ON p.zakaz_id = z.id
JOIN public.tovary t ON t.id = p.tovar_id
JOIN public.kategorii k ON k.id = t.kategoriya_id
WHERE z.status = 'Завершён'
GROUP BY t.id, k.nazvanie;

CREATE VIEW public.otchet_sotrudniki WITH (security_invoker = true) AS
SELECT s.id AS sotrudnik_id, s.fio, s.dolzhnost,
       count(*) FILTER (WHERE z.status = 'Завершён') AS zaversheno,
       count(*) FILTER (WHERE z.status IN ('Новый','В сборке','Готов')) AS v_rabote
FROM public.sotrudniki s
LEFT JOIN public.sotrudniki_zakazy n ON n.sotrudnik_id = s.id
LEFT JOIN public.zakazy z ON z.id = n.zakaz_id
GROUP BY s.id;

GRANT SELECT ON public.otchet_set, public.otchet_magaziny, public.otchet_tovary,
    public.otchet_sotrudniki TO cvety_admin, cvety_analitik;

CREATE INDEX zakazy_magazin_data_idx ON public.zakazy (magazin_id, data_zakaza);
CREATE INDEX partii_fefo_idx ON public.partii (magazin_id, material_id, goden_do, data_postavki, id)
    WHERE ostatok > 0;
CREATE INDEX spisaniya_zakaz_idx ON public.spisaniya (zakaz_id) WHERE zakaz_id IS NOT NULL;

COMMENT ON DATABASE cvety IS 'cvety-stage3-test';

-- Слоты доставки и операции веб-интерфейса

CREATE TABLE public.sloty_dostavki (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    magazin_id integer NOT NULL REFERENCES public.magaziny(id),
    nachalo timestamptz NOT NULL,
    mest_sborki integer NOT NULL CHECK (mest_sborki BETWEEN 0 AND 1000),
    mest_kurerov integer NOT NULL CHECK (mest_kurerov BETWEEN 0 AND 1000),
    zanyato integer NOT NULL DEFAULT 0 CHECK (zanyato >= 0),
    UNIQUE (magazin_id, nachalo)
);

ALTER TABLE public.zakazy ADD COLUMN slot_dostavki_id integer REFERENCES public.sloty_dostavki(id);
CREATE INDEX zakazy_slot_dostavki_idx ON public.zakazy(slot_dostavki_id);
REVOKE ALL ON public.sloty_dostavki FROM PUBLIC;

CREATE FUNCTION cvety_ops.uchest_slot_dostavki() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    staryi_slot integer;
    novyi_slot integer;
BEGIN
    IF TG_OP <> 'INSERT' AND OLD.status <> 'Отменён' THEN
        staryi_slot := OLD.slot_dostavki_id;
    END IF;
    IF TG_OP <> 'DELETE' THEN
        IF NEW.slot_dostavki_id IS NOT NULL AND NEW.status <> 'Отменён' THEN
            IF NEW.sposob_polucheniya <> 'Доставка' THEN
                NEW.slot_dostavki_id := NULL;
            ELSIF TG_OP = 'UPDATE' AND NEW.slot_dostavki_id = OLD.slot_dostavki_id
                AND (NEW.data_polucheniya, NEW.magazin_id)
                    IS DISTINCT FROM (OLD.data_polucheniya, OLD.magazin_id) THEN
                SELECT id INTO NEW.slot_dostavki_id FROM public.sloty_dostavki
                WHERE magazin_id = NEW.magazin_id AND nachalo = NEW.data_polucheniya;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'На выбранное время нет слота доставки' USING ERRCODE = 'P4201';
                END IF;
            END IF;
            novyi_slot := NEW.slot_dostavki_id;
        END IF;
    END IF;

    IF novyi_slot IS DISTINCT FROM staryi_slot THEN
        PERFORM id FROM public.sloty_dostavki
        WHERE id IN (staryi_slot, novyi_slot) ORDER BY id FOR UPDATE;
        IF novyi_slot IS NOT NULL THEN
            UPDATE public.sloty_dostavki SET zanyato = zanyato + 1
            WHERE id = novyi_slot AND magazin_id = NEW.magazin_id AND nachalo = NEW.data_polucheniya
              AND nachalo > statement_timestamp() AND zanyato < least(mest_sborki, mest_kurerov);
            IF NOT FOUND THEN
                RAISE EXCEPTION 'Слот уже недоступен. Выберите другое время доставки' USING ERRCODE = 'P4201';
            END IF;
        END IF;
        IF staryi_slot IS NOT NULL THEN
            UPDATE public.sloty_dostavki SET zanyato = zanyato - 1 WHERE id = staryi_slot;
        END IF;
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER uchest_slot_dostavki
BEFORE INSERT OR UPDATE OF slot_dostavki_id, magazin_id, data_polucheniya, sposob_polucheniya, status OR DELETE
ON public.zakazy FOR EACH ROW EXECUTE FUNCTION cvety_ops.uchest_slot_dostavki();

CREATE FUNCTION cvety_ops.varianty_dostavki(p_magazin integer, p_nachalo timestamptz, p_tovar integer)
RETURNS TABLE(slot_id integer, magazin_id integer, magazin text, adres text,
    nachalo timestamptz, vid text, sostoyanie text, mozhno_oformit boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF NOT (pg_has_role(session_user, 'cvety_admin', 'USAGE') OR cvety_ops.moi_magazin(p_magazin)) THEN
        RAISE EXCEPTION 'Нет доступа к магазину' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    WITH zapros AS (
        SELECT d.id, m.id AS m_id, m.nazvanie, m.adres AS m_adres, p_nachalo AS s_nachalo,
            'Запрошенное время'::text AS tip,
            CASE
                WHEN p_nachalo <= statement_timestamp() THEN 'Время уже прошло'
                WHEN d.id IS NULL THEN 'На это время нет слота'
                WHEN d.zanyato >= d.mest_sborki AND d.zanyato >= d.mest_kurerov
                    THEN 'Сборка занята, курьеров нет'
                WHEN d.zanyato >= d.mest_sborki THEN 'Все места сборки заняты'
                WHEN d.zanyato >= d.mest_kurerov THEN 'Нет свободного курьера'
                WHEN NOT EXISTS (SELECT 1 FROM public.assortiment a
                    WHERE a.magazin_id = m.id AND a.tovar_id = p_tovar AND a.v_prodazhe)
                    THEN 'Товар не продаётся в этом магазине'
                ELSE 'Свободно'
            END AS status
        FROM public.magaziny m LEFT JOIN public.sloty_dostavki d
            ON d.magazin_id = m.id AND d.nachalo = p_nachalo
        WHERE m.id = p_magazin
    ), svobodnye AS (
        SELECT d.id, m.id AS m_id, m.nazvanie, m.adres AS m_adres, d.nachalo AS s_nachalo,
            CASE WHEN m.id = p_magazin THEN 'Другое время' ELSE 'Другой магазин' END AS tip
        FROM public.sloty_dostavki d JOIN public.magaziny m ON m.id = d.magazin_id
        WHERE m.gorod_id = (SELECT gorod_id FROM public.magaziny WHERE id = p_magazin)
          AND d.nachalo >= p_nachalo AND d.nachalo > statement_timestamp()
          AND d.nachalo < greatest(p_nachalo, statement_timestamp()) + interval '7 days'
          AND (m.id, d.nachalo) IS DISTINCT FROM (p_magazin, p_nachalo)
          AND d.zanyato < least(d.mest_sborki, d.mest_kurerov)
          AND EXISTS (SELECT 1 FROM public.assortiment a
              WHERE a.magazin_id = m.id AND a.tovar_id = p_tovar AND a.v_prodazhe)
    ), varianty AS (
        (SELECT * FROM svobodnye WHERE m_id = p_magazin ORDER BY s_nachalo, id LIMIT 2)
        UNION ALL
        (SELECT * FROM svobodnye WHERE m_id <> p_magazin
         ORDER BY s_nachalo, m_id, id LIMIT 2)
    )
    SELECT z.id, z.m_id, z.nazvanie, z.m_adres, z.s_nachalo, z.tip, z.status,
        z.status = 'Свободно'
    FROM zapros z
    UNION ALL
    SELECT v.id, v.m_id, v.nazvanie, v.m_adres, v.s_nachalo, v.tip, 'Свободно'::text,
        pg_has_role(session_user, 'cvety_admin', 'USAGE') OR cvety_ops.moi_magazin(v.m_id)
    FROM varianty v WHERE EXISTS (SELECT 1 FROM zapros z WHERE z.status <> 'Свободно');
END;
$$;

CREATE FUNCTION cvety_ops.oformit_dostavku(p_slot integer, p_fio text, p_telefon text,
    p_adres text, p_tovar integer, p_kolichestvo integer) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    slot public.sloty_dostavki%ROWTYPE;
    klient integer;
    zakaz integer;
BEGIN
    SELECT * INTO slot FROM public.sloty_dostavki WHERE id = p_slot;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Слот доставки не найден' USING ERRCODE = 'P4201';
    END IF;
    PERFORM cvety_ops.proverit_magazin(slot.magazin_id);
    IF p_kolichestvo IS NULL OR p_kolichestvo <= 0 THEN
        RAISE EXCEPTION 'Введите количество больше нуля' USING ERRCODE = '23514';
    END IF;
    IF slot.nachalo <= statement_timestamp() THEN
        RAISE EXCEPTION 'Время доставки уже прошло' USING ERRCODE = 'P4201';
    END IF;
    klient := cvety_ops.oformit_klienta(slot.magazin_id, p_fio, p_telefon);
    zakaz := cvety_ops.sozdat_zakaz(klient, slot.magazin_id, slot.nachalo, 'Доставка', p_adres);
    PERFORM cvety_ops.ustanovit_poziciyu(zakaz, p_tovar, p_kolichestvo);
    UPDATE public.zakazy SET slot_dostavki_id = p_slot WHERE id = zakaz;
    RETURN zakaz;
END;
$$;

CREATE FUNCTION cvety_ops.nastroit_slot(p_magazin integer, p_nachalo timestamptz,
    p_sborka integer, p_kurery integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    PERFORM cvety_ops.proverit_magazin(p_magazin);
    IF p_nachalo <= statement_timestamp() THEN
        RAISE EXCEPTION 'Укажите время в будущем' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.sloty_dostavki(magazin_id, nachalo, mest_sborki, mest_kurerov)
    VALUES (p_magazin, p_nachalo, p_sborka, p_kurery)
    ON CONFLICT (magazin_id, nachalo) DO UPDATE
        SET mest_sborki = excluded.mest_sborki, mest_kurerov = excluded.mest_kurerov;
END;
$$;

CREATE FUNCTION cvety_ops.raspisanie_dostavki()
RETURNS TABLE(magazin_id integer, magazin text, nachalo timestamptz,
    mest_sborki integer, mest_kurerov integer, zanyato integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
    SELECT d.magazin_id, m.nazvanie, d.nachalo, d.mest_sborki, d.mest_kurerov, d.zanyato
    FROM public.sloty_dostavki d JOIN public.magaziny m ON m.id = d.magazin_id
    WHERE d.nachalo > statement_timestamp()
      AND (pg_has_role(session_user, 'cvety_admin', 'USAGE') OR cvety_ops.moi_magazin(d.magazin_id))
    ORDER BY d.nachalo, d.magazin_id
$$;

CREATE FUNCTION cvety_ops.zaregistrirovat_login(p_login text, p_scram text,
    p_gruppa text, p_sotrudnik integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF NOT pg_has_role(session_user, 'cvety_admin', 'USAGE') THEN
        RAISE EXCEPTION 'Регистрация доступна администратору' USING ERRCODE = '42501';
    END IF;
    IF p_login IS NULL OR p_login !~ '^cvety_user_[a-z0-9_]{2,30}$'
       OR p_scram IS NULL OR p_scram !~ '^SCRAM-SHA-256[$]4096:[A-Za-z0-9+/=]+[$][A-Za-z0-9+/=]+:[A-Za-z0-9+/=]+$'
       OR p_gruppa IS NULL OR p_gruppa NOT IN ('cvety_analitik','cvety_menedzher','cvety_prodavec','cvety_florist')
       OR (p_gruppa <> 'cvety_analitik' AND p_sotrudnik IS NULL) THEN
        RAISE EXCEPTION 'Проверьте логин, роль и сотрудника' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = p_login) THEN
        RAISE EXCEPTION 'Этот логин уже занят' USING ERRCODE = '23505';
    END IF;
    IF p_sotrudnik IS NOT NULL THEN
        UPDATE public.sotrudniki SET login = p_login WHERE id = p_sotrudnik AND login IS NULL;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Сотрудник не найден или у него уже есть логин' USING ERRCODE = '23514';
        END IF;
    END IF;
    EXECUTE format('CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEROLE NOCREATEDB NOREPLICATION NOBYPASSRLS PASSWORD %L',
        p_login, p_scram);
    EXECUTE format('GRANT %I TO %I WITH INHERIT TRUE, SET FALSE, ADMIN FALSE', p_gruppa, p_login);
END;
$$;

REVOKE ALL ON FUNCTION cvety_ops.uchest_slot_dostavki(),
    cvety_ops.varianty_dostavki(integer,timestamptz,integer),
    cvety_ops.oformit_dostavku(integer,text,text,text,integer,integer),
    cvety_ops.nastroit_slot(integer,timestamptz,integer,integer),
    cvety_ops.raspisanie_dostavki(),
    cvety_ops.zaregistrirovat_login(text,text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION cvety_ops.varianty_dostavki(integer,timestamptz,integer),
    cvety_ops.oformit_dostavku(integer,text,text,text,integer,integer)
TO cvety_admin, cvety_menedzher, cvety_prodavec;
GRANT EXECUTE ON FUNCTION cvety_ops.nastroit_slot(integer,timestamptz,integer,integer),
    cvety_ops.raspisanie_dostavki() TO cvety_admin, cvety_menedzher;
GRANT EXECUTE ON FUNCTION cvety_ops.zaregistrirovat_login(text,text,text,integer) TO cvety_admin;
GRANT EXECUTE ON FUNCTION cvety_ops.sozdat_zayavku(integer,integer,numeric) TO cvety_admin, cvety_menedzher;

COMMIT;
