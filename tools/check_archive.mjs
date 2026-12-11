// Invoke only the MoonBit SCL parser, without adding a KBM, period or frequency constraint.
import {readFileSync} from "node:fs";
import {pathToFileURL} from "node:url";
const {parse_one} = await import(pathToFileURL(process.argv[2]).href);
const payload = JSON.parse(readFileSync(0, "utf8"));
process.stdout.write(JSON.stringify(payload.map(text => JSON.parse(parse_one(text)))));
