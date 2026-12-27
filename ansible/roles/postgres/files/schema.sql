-- Données fictives du cœur bancaire de démonstration.
CREATE TABLE IF NOT EXISTS accounts (
  id       integer PRIMARY KEY,
  holder   text NOT NULL,
  kind     text NOT NULL,
  balance  numeric(12, 2) NOT NULL
);

INSERT INTO accounts (id, holder, kind, balance) VALUES
  (1, 'Client de démonstration A', 'Compte courant', 18250.40),
  (2, 'Client de démonstration A', 'Épargne', 64000.00),
  (3, 'Client de démonstration B', 'Compte courant', 7320.15),
  (4, 'Client de démonstration C', 'Compte professionnel', 121540.75)
ON CONFLICT (id) DO NOTHING;

GRANT USAGE ON SCHEMA public TO corebank_reader;
GRANT SELECT ON accounts TO corebank_reader;
