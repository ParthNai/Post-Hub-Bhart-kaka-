const httpStatus = require("http-status");
const { Category, Subcategory } = require("../../models");
const Festival = require("../../models/festival.model");
const { getCurrentWeekday, getUserCategory, isSubcategoryVisible } = require("./category.service");

const all = async (data, userId) => {
  try {
    let template
    if (data.subcategoryId) {
      const subcategory = await Subcategory.findById(data.subcategoryId)
      const userCategory = await getUserCategory(userId);
      if (!isSubcategoryVisible(subcategory, userCategory, getCurrentWeekday())) {
        return {
          status: httpStatus.NOT_FOUND,
          message: "Subcategory not found",
        };
      }
      template = subcategory.subcategoryImages
    } else if (data.festivalId) {
      const festival = await Festival.findById(data.festivalId)
      template = festival.festivalImages
    }
    return {
      status: httpStatus.OK,
      data: { template: template, frames: [] },
    };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }

};

module.exports = {
  all,
};
