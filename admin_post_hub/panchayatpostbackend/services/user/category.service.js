const httpStatus = require("http-status");
const { Category, Subcategory, Image, User } = require("../../models");

const getCurrentWeekday = () => new Date().toLocaleDateString('en-US', {
  weekday: 'long',
  timeZone: 'Asia/Kolkata',
}).toLowerCase();

const getUserCategory = async (userId) => {
  if (!userId) return null;
  const user = await User.findById(userId).select('userCategory').lean();
  return user && user.userCategory ? user.userCategory : null;
};

const isSubcategoryVisible = (subcategory, userCategory, weekday) => (
  subcategory &&
  subcategory.status === true &&
  (!subcategory.weekday || subcategory.weekday === weekday) &&
  (!subcategory.targetUserCategory || subcategory.targetUserCategory === userCategory)
);

const all = async (id, userId) => {
  try {
    const cat = await Category.findById(id)
    const userCategory = await getUserCategory(userId);
    const visibleCategories = [{ targetUserCategory: null }];
    if (userCategory) {
      visibleCategories.push({ targetUserCategory: userCategory });
    }
    const weekday = getCurrentWeekday();
    const subs = await Subcategory.find({
      categoryId: cat._id,
      status: true,
      $and: [
        { $or: [{ weekday: null }, { weekday }] },
        { $or: visibleCategories },
      ],
    }).sort({ createdAt: 1 })

    const images = await Promise.all(subs.map(async (s) => {

      const subimages =
        await Image.find({ subcategoryId: s.id || s._id })

      return { ...s._doc, images: subimages }
    }))
    const catData = {
      ...cat._doc,
      subCategories: images
    }
    return {
      status: httpStatus.OK,
      data: catData
    };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }

};

const getSubcategory = async (id, userId) => {
  try {
    const [subcategory, userCategory] = await Promise.all([
      Subcategory.findById(id).lean(),
      getUserCategory(userId),
    ]);
    if (!isSubcategoryVisible(subcategory, userCategory, getCurrentWeekday())) {
      return {
        status: httpStatus.NOT_FOUND,
        message: 'Subcategory not found',
      };
    }

    const subimages = await Image.find({ subcategoryId: id })
    return {
      status: httpStatus.OK,
      data: subimages
    };
  } catch (error) {
    console.log(error);
    return { status: httpStatus.INTERNAL_SERVER_ERROR, message: error };
  }

};

module.exports = {
  all,
  getSubcategory,
  getCurrentWeekday,
  getUserCategory,
  isSubcategoryVisible,
};
