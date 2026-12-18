// Loads Docker secrets when they are mounted; otherwise the environment is used.
import { existsSync, readFileSync } from 'node:fs';

for (const [name, file] of [['JWT_SECRET', 'jwt_secret'], ['MONGO_URI', 'mongo_uri']]) {
  const path = `/run/secrets/${file}`;
  if (existsSync(path)) process.env[name] = readFileSync(path, 'utf8').trim();
}
