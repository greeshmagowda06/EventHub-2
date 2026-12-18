const os = require("os");
console.log("Application started");
console.log("Current user:", os.userInfo().username);
console.log("User ID:", process.getuid());
