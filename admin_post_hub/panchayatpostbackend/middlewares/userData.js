const { UserBusiness, UserElection, UserPanchayat, Subscription, User, Image, Frame } = require("../models");
const moment = require('moment');
const config = require("../config/config");

const getUserData = async (user, imageBaseUrl) => {
    const customDetails = user.customDetails && typeof user.customDetails === 'object' && !Array.isArray(user.customDetails)
        ? user.customDetails
        : {}
    const profilePhotoDetail = Object.entries(customDetails).find(([key, value]) => (
        typeof value === 'string' &&
        /^(?=.*(?:profile|user|personal|left|right|side))(?=.*(?:photo|picture|image|avatar|pic))|^(?:photo|picture|image|avatar|pic)$/i.test(key) &&
        !/(?:party|logo|symbol)/i.test(key)
    ))
    const storedProfileImage = typeof user.profileImage === 'string' ? user.profileImage.trim() : ''
    const profileImageIsPlaceholder = /^https?:\/\/ui-avatars\.com\/api\//i.test(storedProfileImage)
    const resolvedProfileImage = storedProfileImage && !profileImageIsPlaceholder
        ? storedProfileImage
        : profilePhotoDetail ? profilePhotoDetail[1] : storedProfileImage
    const normalizeImageUrl = (value) => {
        if (typeof value !== 'string' || !value.trim()) return value
        const imageUrl = value.trim()
        if (/^data:image\//i.test(imageUrl)) return imageUrl
        try {
            const parsedUrl = new URL(imageUrl)
            if (parsedUrl.protocol === 'http:' || parsedUrl.protocol === 'https:') return parsedUrl.href
        } catch (error) {
            if (!imageBaseUrl) return imageUrl
        }
        if (!imageBaseUrl) return imageUrl
        try {
            return new URL(imageUrl.replace(/^\/+/, ''), `${imageBaseUrl.replace(/\/+$/, '')}/`).href
        } catch (error) {
            return imageUrl
        }
    }
    const normalizedProfileImage = normalizeImageUrl(resolvedProfileImage)
    const normalizedCustomDetails = { ...customDetails }
    Object.entries(normalizedCustomDetails).forEach(([key, value]) => {
        if (/(?:photo|picture|image|avatar|pic)/i.test(key) && !/(?:party|logo|symbol)/i.test(key)) {
            normalizedCustomDetails[key] = normalizeImageUrl(value)
        }
    })
    const frameData = {
        userName: user.name || '',
        userPhoto: normalizedProfileImage,
        designation: user.occupation || customDetails.designation || '',
        village: user.village || customDetails.village || '',
        mobile: user.mobile ? String(user.mobile) : '',
        email: user.email || customDetails.email || '',
        userCategory: user.userCategory || null,
        customDetails: normalizedCustomDetails,
    }
    Object.entries(normalizedCustomDetails).forEach(([key, value]) => {
        frameData[`customDetails.${key}`] = value
    })

    const business = await UserBusiness.findOne({ userId: user._id || user.id }) || { _doc: {} }
    const businessImages = await Image.find({ userId: user._id || user.id, userType: 'business' })
    let newBusinessImages = []
    businessImages.map(img => {
        newBusinessImages.push(img.path)
    })
    const businessData = {
        ...business._doc,
        businessFrame: newBusinessImages
    }

    const panchayat = await UserPanchayat.findOne({ userId: user._id || user.id }) || { _doc: {} }
    const panchayatImages = await Image.find({ userId: user._id || user.id, userType: user.userType })

    let newPanchayatImages = []
    panchayatImages.map(img => {
        newPanchayatImages.push(img.path)
    })
    const panchayatData = {
        ...panchayat._doc,
        panchayatFrame: newPanchayatImages
    }
    const election = await UserElection.findOne({ userId: user._id || user.id }) || { _doc: {} }
    const electionImages = await Image.find({ userId: user._id || user.id, userType: user.userType })
    let newElectionImages = []
    electionImages.map(img => {
        newElectionImages.push(img.path)
    })
    const electionData = {
        ...election._doc,
        candidateFrame: newElectionImages
    }

    // const remainingDays = moment().diff(moment(user.createdAt), 'days')
    // const freeDays = process.env.FREE_DAYS
    // if (!user.subscription && remainingDays <= freeDays) {
    //     const newuser = await User.findByIdAndUpdate(user._id || user.id, { subscription: { subscriptionName: `Free trial for ${freeDays} Days`, endDate: moment(user.createdAt).add(freeDays, 'days').toDate() } }, { new: true })
    //     return { ...newuser._doc || newuser, razorPayKey: config.razorpay.key_id, profileData: { ...business._doc, ...panchayat._doc, ...electionData } };
    // }

    const userData = {
        razorPayKey: config.razorpay.key_id,
        appVersion: config.appVersion.version,
        profileData: { ...businessData, ...panchayatData, ...electionData },
        frameData,
        customDetails: normalizedCustomDetails,
        profileImage: normalizedProfileImage,
    }
    if (user.subscription && user.subscription.endDate) {
        if (!moment(user.subscription.endDate).isAfter(moment().endOf('day'))) {
            const newuser = await User.findByIdAndUpdate(user._id || user.id, { subscription: null }, { new: true })
            return { ...newuser._doc || newuser, ...userData };
        }
    }

    const checkLastLoginDate = await User.findById(user._id || user.id)
    if (moment(checkLastLoginDate.lastLoginDate).startOf('day').isBefore(moment().startOf('day'))) {
        await User.findByIdAndUpdate({ todayDownloadCount: 0 })
    }

    return { ...user._doc || user, ...userData, };
};

module.exports = getUserData;
