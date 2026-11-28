const express = require("express");
const { notificationController } = require("../../controllers/user");
const looseVerify = require("../../middlewares/looseVerifyToken");

const router = express.Router();

router.post("/register", looseVerify, notificationController.register);
router.post("/unregister", looseVerify, notificationController.unregister);
router.get("/list", looseVerify, notificationController.listNotifications);
router.post('/sendnotification', notificationController.sendNotifications);


module.exports = router;
