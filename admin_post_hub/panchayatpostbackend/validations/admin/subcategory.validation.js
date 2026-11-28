const Joi = require('joi');
const { objectId } = require('../custom.validation');

const create = (data) => {
    const schema = Joi.object({
        categoryId: Joi.string().custom(objectId).required().label('Category'),
        subcategoryName: Joi.string().required().label('Subcategory Name'),
        weekday: Joi.string()
            .valid('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday')
            .allow(null),
        targetUserCategory: Joi.string().max(100).allow('', null),
        // subcategoryImage: Joi.string().required().label('Subcategory Image')
    }).unknown();
    return schema.validate(data);
}

module.exports = {
    create,
};
