const httpStatus = require("http-status");
const { FestivalPost, Festival, Image, Token, Notification, User } = require("../../models");
const moment = require("moment");

let admin = null;
try {
  admin = require("firebase-admin");
  const serviceAccount = require("../../firebase.json");
  const config = require("../../config/config");
  if (!admin.apps.length) {
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
      databaseURL: config.mongoose.url,
    });
  }
} catch (err) {
  console.log("Firebase admin optional init skipped:", err.message);
  admin = null;
}

const register = async (data, userId) => {
  try {
    const rawToken = data && (data.token || data.fcmToken);
    if (typeof rawToken !== "string" || !rawToken.trim()) {
      return { status: httpStatus.BAD_REQUEST, message: "A valid device token is required." };
    }
    if (!userId) {
      return {
        status: httpStatus.UNAUTHORIZED,
        message: "Sign in before registering this device so party-targeted notifications can be delivered.",
      };
    }

    const user = await User.findById(userId).select("_id").lean();
    if (!user) {
      return {
        status: httpStatus.UNAUTHORIZED,
        message: "The login session is no longer valid. Sign in again before registering this device.",
      };
    }

    const tokenData = { token: rawToken.trim() };
    tokenData.userId = user._id;
    await Token.findOneAndUpdate(
      { token: tokenData.token },
      { $set: tokenData },
      { upsert: true, new: true, setDefaultsOnInsert: true }
    );
    return {
      status: httpStatus.OK,
      message: "Device token registered and linked to the signed-in account.",
      data: { linkedToUser: true },
    };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }
};

const unregister = async (data, userId) => {
  try {
    const rawToken = data && (data.token || data.fcmToken);
    if (typeof rawToken !== "string" || !rawToken.trim()) {
      return { status: httpStatus.BAD_REQUEST, message: "A valid device token is required." };
    }
    if (!userId) {
      return {
        status: httpStatus.UNAUTHORIZED,
        message: "Sign in before unregistering this device.",
      };
    }

    const user = await User.findById(userId).select("_id").lean();
    if (!user) {
      return {
        status: httpStatus.UNAUTHORIZED,
        message: "The login session is no longer valid. Sign in again before unregistering this device.",
      };
    }

    const result = await Token.updateMany(
      { token: rawToken.trim(), userId: user._id },
      { $set: { userId: null } }
    );
    return {
      status: httpStatus.OK,
      message: "Token unregistered successfully",
      data: { unlinked: result.nModified > 0 },
    };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }
};

const listNotifications = async (limit = 20, userId) => {
  try {
    const parsedLimit = Math.min(Math.max(parseInt(limit, 10) || 20, 1), 100);
    const user = userId ? await User.findById(userId).select("userCategory").lean() : null;
    const audienceFilter = user && user.userCategory
      ? { $or: [{ targetUserCategory: null }, { targetUserCategory: user.userCategory }] }
      : { targetUserCategory: null };
    const items = await Notification.find(audienceFilter)
      .sort({ createdAt: -1 })
      .limit(parsedLimit)
      .lean();
    return {
      status: httpStatus.OK,
      data: items,
    };
  } catch (error) {
    console.log(error);
    return {
      status: httpStatus.INTERNAL_SERVER_ERROR,
      message: "Failed to load notifications",
    };
  }
};

const normalizeNotificationImageUrl = (rawUrl) => {
  if (!rawUrl || typeof rawUrl !== "string") return "";
  let url = rawUrl.trim();
  if (!url) return "";
  url = url.replace(/^https?:\/\/egrampost\.com\//i, "http://panchayat.kparkit.com/");
  if (url.startsWith("http://") || url.startsWith("https://")) {
    return url;
  }
  const cleanPath = url.startsWith("/") ? url : `/${url}`;
  return `http://panchayat.kparkit.com${cleanPath}`;
};

const sendNotifications = async ({
  title,
  body,
  imageUrl,
  type = "post",
  refId = "",
  targetUserCategory = null,
}) => {
  try {
    const resolvedImageUrl = normalizeNotificationImageUrl(imageUrl);
    let targetTokens = [];
    if (targetUserCategory) {
      if (!admin) {
        return {
          status: httpStatus.SERVICE_UNAVAILABLE,
          message: "Party-specific push notifications are unavailable because Firebase is not configured.",
        };
      }
      const users = await User.find({ userCategory: targetUserCategory }).select("_id").lean();
      const userIds = users.map((user) => user._id);
      if (!userIds.length) {
        return {
          status: httpStatus.CONFLICT,
          message: "No registered accounts match the selected party. Confirm the user's saved party matches the selected audience.",
        };
      }

      targetTokens = await Token.find({ userId: { $in: userIds } }).select("token").lean();
      targetTokens = targetTokens.map((item) => item.token).filter(Boolean);
      if (!targetTokens.length) {
        return {
          status: httpStatus.CONFLICT,
          message: "Accounts match this party, but no linked device tokens were found. In the mobile app, register the current FCM token at /api/notification/register after login and confirm the response contains linkedToUser: true. Existing installs must register again.",
        };
      }
    }

    const saved = await Notification.create({
      title: title || "Panchayat Post",
      body: body || "New post available",
      imageUrl: resolvedImageUrl,
      type,
      refId: refId ? String(refId) : "",
      targetUserCategory: targetUserCategory || null,
    });

    if (admin) {
      const fcmNotification = {
        title: saved.title,
        body: saved.body,
        ...(saved.imageUrl && saved.imageUrl.startsWith("http")
          ? { imageUrl: saved.imageUrl }
          : {}),
      };
      const android = {
        priority: "high",
        notification: {
          channelId: "panchayat_post_notifications",
          ...(saved.imageUrl && saved.imageUrl.startsWith("http")
            ? { imageUrl: saved.imageUrl }
            : {}),
        },
      };
      const messageData = {
        type: String(saved.type || "post"),
        refId: String(saved.refId || ""),
        imageUrl: String(saved.imageUrl || ""),
      };

      if (targetUserCategory) {
        let successCount = 0;
        for (let i = 0; i < targetTokens.length; i += 100) {
          const batch = targetTokens.slice(i, i + 100);
          const results = await Promise.all(batch.map(async (token) => {
            try {
              await admin.messaging().send({
                token,
                notification: fcmNotification,
                android,
                data: messageData,
              });
              return true;
            } catch (error) {
              console.log("Party-targeted FCM send failed:", error.message);
              return false;
            }
          }));
          successCount += results.filter(Boolean).length;
        }

        if (!successCount) {
          return {
            status: httpStatus.BAD_GATEWAY,
            message: "The notification was saved for the selected party, but push delivery failed for all registered devices.",
          };
        }
        return {
          status: httpStatus.OK,
          message: `Notification sent to ${successCount} device(s) in the selected party.`,
          data: saved,
        };
      }

      try {
        await admin.messaging().send({
          topic: "panchayat_post_all",
          notification: fcmNotification,
          android,
          data: messageData,
        });
      } catch (topicErr) {
        console.log("FCM topic broadcast skipped:", topicErr.message);
      }

      try {
        const alltokens = await Token.find().lean();
        const tokens = alltokens.map((t) => t.token).filter(Boolean);
        for (let i = 0; i < tokens.length; i += 500) {
          const batch = tokens.slice(i, i + 500);
          if (batch.length > 0) {
            await admin.messaging().sendMulticast({
              tokens: batch,
              notification: fcmNotification,
            });
          }
        }
      } catch (fcmErr) {
        console.log("FCM token broadcast skipped:", fcmErr.message);
      }
    }

    return {
      status: httpStatus.OK,
      message: "Notification sent successfully",
      data: saved,
    };
  } catch (error) {
    console.log(error);
    return {
      status: httpStatus.INTERNAL_SERVER_ERROR,
      message: "Failed to send notification",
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
    await Promise.all(
      getTodayFestival.map(async (f) => {
        const festival = await Festival.findById(f.festivalId);
        if (!festival) {
          console.log(`Skipping today's festival post ${f._id}: festival ${f.festivalId} was not found.`);
          return;
        }
        const title = festival.festivalName;
        const body = festival.festivalDescription;
        const image = await Image.findOne({ festivalId: f.festivalId });
        const imageUrl = image && image.path ? `https://egrampost.com/${image.path}` : "";
        const result = await sendNotifications({
          title: title,
          body: body,
          imageUrl: imageUrl,
          type: "festival",
          refId: f.festivalId,
          targetUserCategory: f.targetUserCategory || null,
        });
        if (result.status !== httpStatus.OK) {
          console.log(`Today's festival notification for ${f._id} was not delivered: ${result.message}`);
        }
      })
    );
  } catch (error) {
    console.log(error);
    return {
      status: httpStatus.INTERNAL_SERVER_ERROR,
      message: "Failed to send notification",
    };
  }
};

module.exports = {
  register,
  unregister,
  listNotifications,
  sendNotifications,
  sendFestivalNotification,
};
