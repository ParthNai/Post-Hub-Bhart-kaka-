const httpStatus = require("http-status");
const { FestivalPost, Festival, Image } = require("../../models");
const moment = require("moment");
const firebaseAdmin = require("firebase-admin");
const config = require("../../config/config");

const notificationTopic = config.fcm.notificationTopic;
const buildNotificationImageUrl = (image) => {
  const imagePath =
    image && typeof image.path === "string" ? image.path.trim() : "";
  if (!imagePath) return undefined;
  if (/^https?:\/\//i.test(imagePath)) return imagePath;
  return `https://egrampost.com/${imagePath.replace(/^\/+/, "")}`;
};

const sendNotifications = async ({ title, body, imageUrl }) => {
  if (
    typeof title !== "string" ||
    !title.trim() ||
    typeof body !== "string" ||
    !body.trim()
  ) {
    return {
      status: httpStatus.BAD_REQUEST,
      message: "Notification title and body are required",
    };
  }

  try {
    if (!firebaseAdmin.apps.length) {
      firebaseAdmin.initializeApp({
        credential: firebaseAdmin.credential.applicationDefault(),
      });
    }
    const message = {
      topic: notificationTopic,
      notification: {
        title: title.trim(),
        body: body.trim(),
        ...(typeof imageUrl === "string" && imageUrl.trim()
          ? { imageUrl: imageUrl.trim() }
          : {}),
      },
      android: {
        priority: "high",
        notification: {
          channelId: "panchayat_post_notifications",
        },
      },
    };
    const messageId = await firebaseAdmin.messaging().send(message);
    return {
      status: httpStatus.OK,
      message: "Notification accepted by Firebase Cloud Messaging",
      messageId,
    };
  } catch (error) {
    const credentialsUnavailable = error.code === "app/invalid-credential";
    console.error("[FCM] Notification request failed:", error.message);
    return {
      status: credentialsUnavailable
        ? httpStatus.SERVICE_UNAVAILABLE
        : httpStatus.BAD_GATEWAY,
      message: credentialsUnavailable
        ? "Firebase Admin credentials are not configured"
        : "Firebase Cloud Messaging could not accept the notification",
    };
  }
};

const sendFestivalNotification = async (data) => {
  try {
    const currentStart = moment().startOf("day").toDate();
    const currentEnd = moment().endOf("day").toDate();
    const getTodayFestival = await FestivalPost.find({
      postStartDate: {
        $gte: currentStart,
        $lte: currentEnd,
      },
      status: true,
    });
    const results = await Promise.all(
      getTodayFestival.map(async (f) => {
        const festival = await Festival.findById(f.festivalId);
        if (!festival) {
          throw new Error(`Festival ${f.festivalId} could not be found`);
        }
        const title = festival.festivalName;
        const body =
          typeof festival.festivalDescription === "string" &&
          festival.festivalDescription.trim()
            ? festival.festivalDescription.trim()
            : `Celebrate ${title} with Panchayat Post!`;
        const image = await Image.findOne({ festivalId: f.festivalId });
        return sendNotifications({
          title,
          body,
          imageUrl: buildNotificationImageUrl(image),
        });
      })
    );
    const failedResult = results.find((result) => result.status !== httpStatus.OK);
    if (failedResult) return failedResult;
    return {
      status: httpStatus.OK,
      message: `Sent ${results.length} festival notification(s)`,
    };
  } catch (error) {
    console.error("[FCM] Festival notification job failed:", error.message);
    return {
      status: httpStatus.INTERNAL_SERVER_ERROR,
      message: "Failed to send notification",
    };
  }
};

module.exports = {
  buildNotificationImageUrl,
  sendNotifications,
  sendFestivalNotification,
};
