-- Executed once by the official postgres image in the relay database.
\getenv app_password RELAY_PASSWORD
CREATE ROLE relay LOGIN PASSWORD :'app_password';
GRANT CONNECT ON DATABASE relay TO relay;
GRANT USAGE, CREATE ON SCHEMA public TO relay;
