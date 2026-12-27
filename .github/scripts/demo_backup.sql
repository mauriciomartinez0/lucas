-- Made-up backup of Money Manager for iPhone, with the tables and columns the app reads. For the CI screenshots.
CREATE TABLE ZASSET (Z_PK INTEGER PRIMARY KEY, ZORDER INTEGER, ZISDEL INTEGER, ZNICNAME VARCHAR, ZGROUPUID VARCHAR, ZUID VARCHAR);
CREATE TABLE ZCATEGORY (Z_PK INTEGER PRIMARY KEY, ZORDER INTEGER, ZSTATUS INTEGER, ZDOTYPE INTEGER, ZNAME VARCHAR, ZPUID VARCHAR, ZUID VARCHAR);
CREATE TABLE ZINOUTCOME (Z_PK INTEGER PRIMARY KEY, ZISDEL INTEGER, ZDATE TIMESTAMP, ZAMOUNT FLOAT, ZCONTENT VARCHAR, ZDO_TYPE VARCHAR,
  ZASSETUID VARCHAR, ZCATEGORYUID VARCHAR, ZCURRENCYUID VARCHAR, ZMEMO VARCHAR, ZTOASSETUID VARCHAR, ZTXUIDTRANS VARCHAR, ZUID VARCHAR);
INSERT INTO ZASSET (ZORDER, ZISDEL, ZNICNAME, ZGROUPUID, ZUID) VALUES
  (0, 0, 'Billetera', '11', 'cash'), (1, 0, 'Nu', '1', 'nu'), (2, 1, 'Cuenta vieja', '4', 'old'), (3, 0, 'Tarjetas de crédito', '2', '2');
INSERT INTO ZCATEGORY (ZORDER, ZSTATUS, ZDOTYPE, ZNAME, ZPUID, ZUID) VALUES
  (0, 0, 1, '🍜 Comida', '0', '1'), (1, 0, 1, '🚖 Transporte', '0', '2'), (2, 0, 1, 'favor', '', 'f1'), (3, 2, 1, 'Cena', '1', '3'),
  (0, 0, 0, '💰 Salario', '0', '4'), (1, 0, 0, 'Favor', '', 'f2'), (2, 0, 0, 'Otro', '0', '5');
-- Dates count from 2001-01-01; these go back from today.
WITH base(now) AS (SELECT strftime('%s', 'now') - 978307200)
INSERT INTO ZINOUTCOME (ZISDEL, ZDATE, ZAMOUNT, ZCONTENT, ZDO_TYPE, ZASSETUID, ZCATEGORYUID, ZCURRENCYUID, ZMEMO, ZTOASSETUID, ZTXUIDTRANS, ZUID)
SELECT column1, now - column2 * 86400, column3, column4, column5, column6, column7, 'COP_COP', '', column8, column9, column10 FROM base, (VALUES
  (0, 200, 3200000.0, 'Nómina', '0', 'nu', '4', NULL, NULL, 'E1'),
  (0, 190, 45500.5, 'Almuerzo', '1', 'nu', '1', NULL, NULL, 'E2'),
  (NULL, 150, 18000.0, 'Taxi', '1', 'cash', '2', NULL, NULL, 'E3'),
  (0, 120, 60000.0, 'Cine de Ana', '1', 'nu', 'f1', NULL, NULL, 'E4'),
  (0, 118, 60000.0, 'Ana paga', '0', 'cash', 'f2', NULL, NULL, 'E5'),
  (0, 90, 82000.0, '', '1', 'nu', '3', NULL, NULL, 'E6'),
  (0, 60, 12000.0, 'Difference', '1', 'nu', '-4', NULL, NULL, 'E7'),
  (1, 50, 999999.0, 'Borrado', '1', 'nu', '1', NULL, NULL, 'E8'),
  (0, 40, 200000.0, 'Retiro', '3', 'nu', NULL, 'cash', '00000000-0000-4000-8000-000000000001', 'E9'),
  (0, 40, 200000.0, 'Retiro', '4', 'cash', NULL, 'nu', '00000000-0000-4000-8000-000000000001', 'E10'),
  (0, 30, 500000.0, '', '3', 'nu', NULL, 'old', '00000000-0000-4000-8000-000000000002', 'E11'),
  (0, 30, 500000.0, '', '4', 'old', NULL, 'nu', '00000000-0000-4000-8000-000000000002', 'E12')
);
