const httpStatus = require("http-status");
const { Subcategory, Image } = require("../../models");
const { getFilesData, removeFile } = require("../../utils/functions");
const { subcategoryValidation } = require("../../validations/admin");
const { sendNotifications } = require("../user/notification.service");

const all = async (data) => {
  try {
    const subcategory = await Subcategory.find({ categoryId: data }).sort({ _id: -1 });
    return {
      status: httpStatus.OK,
      data: subcategory,
    };
  } catch (error) {
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }

};

const create = async (data) => {
  try {
    // data.subcategoryImage = await getFilesData(files[0])
    const { error } = await subcategoryValidation.create(data)
    if (error) {
      return ({ status: httpStatus.BAD_REQUEST, message: error.details[0].message })
    }
    if (data.priority !== undefined && data.priority !== null && data.priority !== '') {
      const checkPriority = await Subcategory.findOne({
        categoryId: data.categoryId,
        priority: data.priority,
      });
      if (checkPriority) {
        return { status: httpStatus.CONFLICT, message: "Priority already exists in this category." };
      }
    }
    await Subcategory.create(data);
    return { status: httpStatus.OK, message: "Subcategory Added Successfully" };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }
};

const update = async (data) => {
  try {
    // data.subcategoryImage = await getFilesData(files[0])
    const { error } = subcategoryValidation.create(data)
    if (error) {
      return ({ status: httpStatus.BAD_REQUEST, message: error.details[0].message })
    }
    if (data.priority !== undefined && data.priority !== null && data.priority !== '') {
      const subcategoryId = data._id || data.id;
      const checkPriority = await Subcategory.findOne({
        categoryId: data.categoryId,
        priority: data.priority,
        ...(subcategoryId ? { _id: { $ne: subcategoryId } } : {}),
      });
      if (checkPriority) {
        return { status: httpStatus.CONFLICT, message: "Priority already exists in this category." };
      }
    }

    const update = await Subcategory.findByIdAndUpdate(
      data._id || data.id,
      data
    );
    removeFile(update.subcategoryImage)
    return { status: httpStatus.OK, message: "Subcategory Updated Successfully" };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }
};

const getImages = async (data) => {
  try {
    let subImg = []
    const images = await Image.find({ subcategoryId: data }).sort({ _id: -1 });
    await Promise.all(images.map(img => {
      subImg.push(img.path)
    }))
    return {
      status: httpStatus.OK,
      data: subImg,
    };
  } catch (error) {
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }

};

const uploadImages = async (data, files) => {
  try {
    if (!data || !data.id) {
      return { status: httpStatus.BAD_REQUEST, message: "Subcategory ID is required." };
    }

    const newImages = (await getFilesData(Array.isArray(files) ? files : [])) || [];
    const existingImages = await Image.find({ subcategoryId: data.id });
    if (existingImages.length) {
      await Image.deleteMany({ subcategoryId: data.id });
      removeFile(existingImages.map((image) => image.path).filter(Boolean));
    }

    await Promise.all(newImages.map(async (imagePath) => {
      await Image.create({
        path: imagePath,
        subcategoryId: data.id,
        ...(data.categoryId ? { categoryId: data.categoryId } : {}),
      });
    }))
    return {
      status: httpStatus.OK,
      message: newImages.length
        ? "Subcategory images updated successfully."
        : "Subcategory images removed successfully.",
    };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }
};

const remove = async (data) => {
  try {
    const remove = await Subcategory.findByIdAndDelete(data._id || data.id);
    removeFile(remove.subcategoryImage)
    return { status: httpStatus.OK, message: "Subcategory Deleted Successfully" };
  } catch (error) {
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }
};

const notify = async (data) => {
  try {
    const subcategory = await Subcategory.findById(data.id);
    if (!subcategory) {
      return { status: httpStatus.NOT_FOUND, message: "Subcategory not found." };
    }

    const hasAudienceOverride = Object.prototype.hasOwnProperty.call(data, "targetUserCategory");
    const targetUserCategory = hasAudienceOverride
      ? data.targetUserCategory || null
      : subcategory.targetUserCategory || null;
    const image = await Image.findOne({ subcategoryId: data.id })
    const imageUrl = image && image.path ? `https://egrampost.com/${image.path}` : ""
    const result = await sendNotifications({
      title: subcategory.subcategoryName,
      imageUrl,
      type: "subcategory",
      refId: subcategory._id,
      targetUserCategory,
    })

    if (result.status === httpStatus.OK && hasAudienceOverride) {
      try {
        await Subcategory.findByIdAndUpdate(data.id, { targetUserCategory });
      } catch (error) {
        console.log("Notification sent but subcategory audience update failed:", error);
        return {
          status: httpStatus.INTERNAL_SERVER_ERROR,
          message: "The notification was sent, but post visibility could not be updated. Please check the subcategory audience setting.",
        };
      }

      result.message = `${result.message} Post visibility is now ${targetUserCategory ? "limited to the selected party" : "available to all users"}.`;
    }

    return result;
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: 'Error Sending Notification' };
  }
};

module.exports = {
  all,
  create,
  update,
  remove,
  uploadImages,
  getImages,
  notify
};
