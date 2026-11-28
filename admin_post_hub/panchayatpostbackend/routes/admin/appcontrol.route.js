const express = require('express');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const { AppControl, User } = require('../../models');
const uploadPreloaderVideo = require('../../multer/uploadPreloaderVideo');
const uploadAppLogo = require('../../multer/uploadAppLogo');
const uploadHeroImage = require('../../multer/uploadHeroImage');
const verifyToken = require('../../middlewares/verifyToken');

const router = express.Router();
const PRELOADER_VIDEO_CHUNK_SIZE = 256 * 1024;
const MAX_PRELOADER_VIDEO_SIZE = 50 * 1024 * 1024;
const MAX_PRELOADER_VIDEO_CHUNKS = MAX_PRELOADER_VIDEO_SIZE / PRELOADER_VIDEO_CHUNK_SIZE;
const VIDEO_UPLOAD_ID_PATTERN = /^[a-f\d]{8}-[a-f\d]{4}-[a-f\d]{4}-[a-f\d]{4}-[a-f\d]{12}$/i;
const VIDEO_CHUNK_ROOT = path.join(os.tmpdir(), 'panchayat-preloader-video-chunks');
const USER_FORM_SYSTEM_FIELDS = [
  { key: 'name', label: 'Full name', type: 'text', required: true },
  { key: 'mobile', label: 'Mobile number', type: 'phone', required: true },
  { key: 'pin', label: 'PIN', type: 'pin', required: true, minLength: 1, maxLength: 100, secret: true },
];

async function requireAdmin(req, res) {
  const user = await User.findById(req.userId).select('role');
  if (!user || !['admin', 'superadmin'].includes(user.role)) {
    res.status(403).json({ status: false, message: 'Admin access required' });
    return false;
  }
  return true;
}

async function requireAdminAccess(req, res, next) {
  try {
    if (await requireAdmin(req, res)) next();
  } catch (error) {
    return res.status(500).json({ status: false, message: error.message });
  }
}

function getVideoChunkDirectory(userId, uploadId) {
  const userKey = crypto.createHash('sha256').update(String(userId)).digest('hex');
  return path.join(VIDEO_CHUNK_ROOT, userKey, uploadId);
}

function getHeroImages(homeScreen) {
  const images = Array.isArray(homeScreen?.heroImages)
    ? homeScreen.heroImages.filter((image) => typeof image === 'string' && image.trim())
    : [];
  const rawList = images.length > 0 ? images : homeScreen?.heroImage ? [homeScreen.heroImage] : [];
  return [...new Set(rawList.map((img) => {
    const filename = path.basename(img);
    if (img.includes('homeHero') || filename.startsWith('hero_')) {
      return '/uploaded/image/homeHero/' + filename;
    }
    return img;
  }))];
}

function getHeroImageDiskPath(imageUrl) {
  const relativePath = imageUrl.replace(/^\/+/, '').replace(/\\/g, '/');
  const prefix = 'uploaded/image/homeHero/';
  if (!relativePath.startsWith(prefix)) return null;

  const filename = relativePath.slice(prefix.length);
  if (
    !filename ||
    filename === '.' ||
    filename === '..' ||
    filename !== path.basename(filename) ||
    !/^hero_[a-z0-9_-]+\.(png|jpe?g|webp)$/i.test(filename)
  ) {
    return null;
  }
  return path.join(__dirname, '..', '..', relativePath);
}

function validateUserForm(input) {
  const allowedTypes = new Set(['text', 'textarea', 'number', 'email', 'phone', 'link', 'image']);
  const keyPattern = /^[a-z][a-z0-9_]{0,49}$/;
  const reservedKeys = new Set(USER_FORM_SYSTEM_FIELDS.map((field) => field.key));
  reservedKeys.add('user_category');
  const allKeys = new Set();
  const normalizeField = (field) => {
    if (
      !field ||
      typeof field !== 'object' ||
      typeof field.key !== 'string' ||
      !keyPattern.test(field.key) ||
      reservedKeys.has(field.key) ||
      typeof field.label !== 'string' ||
      !field.label.trim() ||
      field.label.trim().length > 100 ||
      !allowedTypes.has(field.type) ||
      (field.required !== undefined && typeof field.required !== 'boolean') ||
      allKeys.has(field.key)
    ) {
      return null;
    }

    allKeys.add(field.key);
    return {
      key: field.key,
      label: field.label.trim(),
      type: field.type,
      required: field.required === true,
    };
  };

  if (
    !input ||
    typeof input !== 'object' ||
    typeof input.enabled !== 'boolean' ||
    (input.categoryLabel !== undefined &&
      (typeof input.categoryLabel !== 'string' || input.categoryLabel.trim().length > 100)) ||
    !Array.isArray(input.fields) ||
    !Array.isArray(input.categories) ||
    input.fields.length > 50 ||
    input.categories.length > 30
  ) {
    return { error: 'Form must include enabled, fields, and categories.' };
  }

  const fields = input.fields.map(normalizeField);
  if (fields.includes(null)) return { error: 'A common field is invalid or duplicated.' };

  const categoryKeys = new Set();
  const categories = [];
  let totalFields = fields.length;
  for (const category of input.categories) {
    if (
      !category ||
      typeof category.key !== 'string' ||
      !keyPattern.test(category.key) ||
      categoryKeys.has(category.key) ||
      typeof category.label !== 'string' ||
      !category.label.trim() ||
      category.label.trim().length > 100 ||
      !Array.isArray(category.fields) ||
      category.fields.length > 50 ||
      totalFields + category.fields.length > 100
    ) {
      return { error: 'A category option is invalid or duplicated.' };
    }

    categoryKeys.add(category.key);
    totalFields += category.fields.length;
    const categoryFields = category.fields.map(normalizeField);
    if (categoryFields.includes(null)) {
      return { error: `A detail field under ${category.label} is invalid or duplicated.` };
    }
    categories.push({
      key: category.key,
      label: category.label.trim(),
      fields: categoryFields,
    });
  }

  if (input.enabled && categories.length && !(input.categoryLabel || '').trim()) {
    return { error: 'Enter the category question before saving its options.' };
  }

  return {
    value: {
      enabled: input.enabled,
      categoryLabel: (input.categoryLabel || '').trim(),
      fields,
      categories,
    },
  };
}

function formatUserFormResponse(userForm) {
  const categories = userForm.enabled && Array.isArray(userForm.categories)
    ? userForm.categories
    : [];
  const categoryField = !userForm.enabled
    ? null
    : categories.length
      ? {
          key: 'userCategory',
          label: userForm.categoryLabel || 'Select a category',
          type: 'select',
          required: true,
          options: categories.map(({ key, label }) => ({ key, label })),
        }
      : null;
  const frameFields = [
    { key: 'name', label: 'Full name', variableName: 'userName', type: 'text', required: true },
    { key: 'mobile', label: 'Mobile number', variableName: 'mobile', type: 'text', required: true },
    { key: 'profileImage', label: 'User photo', variableName: 'userPhoto', type: 'image', required: false },
  ];

  if (categoryField) {
    frameFields.push({
      ...categoryField,
      variableName: 'userCategory',
      type: 'text',
      inputType: 'select',
    });
  }
  if (userForm.enabled) {
    (Array.isArray(userForm.fields) ? userForm.fields : []).forEach((field) => {
      frameFields.push({
        ...field,
        variableName: `customDetails.${field.key}`,
        frameType: field.type === 'image' ? 'image' : 'text',
        scope: 'All users',
      });
    });
    categories.forEach((category) => {
      (Array.isArray(category.fields) ? category.fields : []).forEach((field) => {
        frameFields.push({
          ...field,
          variableName: `customDetails.${field.key}`,
          frameType: field.type === 'image' ? 'image' : 'text',
          categoryKey: category.key,
          categoryLabel: category.label,
        });
      });
    });
  }

  return {
    ...userForm,
    categoryLabel: userForm.categoryLabel || '',
    systemFields: USER_FORM_SYSTEM_FIELDS,
    categoryField,
    frameFields,
  };
}

function formatAppConfigResponse(config) {
  const plain = config.toObject ? config.toObject() : config;

  const themeColor = plain.globalSettings?.themeColor || '#2563EB';
  const durationSec = plain.preloaderScreen?.durationSeconds || 2.5;
  const durationMs = Math.round(durationSec * 1000);
  const heroTitle = plain.homeScreen?.heroTitle || 'નમસ્તે, સરપંચ શ્રી & ગ્રામજનો! 🙏';
  const heroSubtitle = plain.homeScreen?.heroSubtitle || 'આજના વિશેષ તહેવાર અને પંચાયત પોસ્ટર';
  const noticeText = plain.homeScreen?.noticeBanner?.text || 'Special Diwali & Election Posters Live! 🪔';
  const isHeroVisible = Boolean(plain.homeScreen?.slidersEnabled ?? true);
  let iconUrl = plain.preloaderScreen?.appIcon?.url || '';
  if (iconUrl) {
    iconUrl = iconUrl.replace(/\\/g, '/');
    const filename = path.basename(iconUrl);
    if (iconUrl.includes('appLogo') || filename.startsWith('app_logo_')) {
      iconUrl = '/uploaded/image/appLogo/' + filename;
    }
  }

  const navigation = [
    {
      id: 'scr_splash_001',
      key: 'splash',
      name: 'Splash Preloader',
      description: 'Opening splash screen with video or animated emblem',
      route: '/',
      icon: 'Splash',
      category: 'System',
      status: 'configured',
      version: 1,
      visibilityEnabled: Boolean(plain.preloaderScreen?.enabled ?? true),
      minAppVersion: '1.0.0',
      capabilities: ['dual_arc_loader', 'video_splash', 'brand_logo'],
      layoutConfig: {
        bannerVisible: false,
        activeTheme: plain.globalSettings?.themePreset || 'royal_blue',
        primaryAccent: themeColor,
        cardRadius: '14px',
        sections: []
      }
    },
    {
      id: 'scr_home_001',
      key: 'home',
      name: 'Home',
      description: 'Discover templates, create AI images, and explore festival designs.',
      route: '/home',
      icon: 'Home',
      category: 'Navigation',
      status: 'configured',
      version: 1,
      visibilityEnabled: true,
      minAppVersion: '1.0.0',
      capabilities: ['hero_banner', 'category_rail', 'trending_templates'],
      layoutConfig: {
        bannerVisible: isHeroVisible,
        bannerHeadline: heroTitle,
        bannerSubtitle: heroSubtitle,
        bannerBadge: noticeText,
        headerTitle: 'Panchayat Post',
        activeTheme: plain.globalSettings?.themePreset || 'royal_blue',
        primaryAccent: themeColor,
        cardRadius:
          plain.globalSettings?.borderRadius === 'sharp'
            ? '4px'
            : plain.globalSettings?.borderRadius === 'smooth'
              ? '8px'
              : '14px',
        sections: [
          { id: 'hero', title: 'Hero Banner', enabled: isHeroVisible, order: 1 },
          { id: 'notice', title: 'Notice Marquee', enabled: Boolean(plain.homeScreen?.noticeBanner?.enabled ?? true), order: 2 },
          { id: 'festivals', title: 'Upcoming Festivals', enabled: Boolean(plain.homeScreen?.festivalsEnabled ?? true), order: 3 },
          { id: 'categories', title: 'Category Rail', enabled: Boolean(plain.homeScreen?.categoriesEnabled ?? true), order: 4 },
          { id: 'greetings', title: 'Daily Greetings', enabled: Boolean(plain.homeScreen?.greetingsEnabled ?? true), order: 5 }
        ]
      }
    },
    {
      id: 'scr_festivals_002',
      key: 'festivals',
      name: 'Festivals & Events',
      description: 'Festival posters, upcoming dates, and cultural event designs.',
      route: '/festivals',
      icon: 'Calendar',
      category: 'Content',
      status: 'configured',
      version: 1,
      visibilityEnabled: Boolean(plain.homeScreen?.festivalsEnabled ?? true),
      minAppVersion: '1.0.0',
      capabilities: ['festival_calendar', 'download_poster', 'share_poster'],
      layoutConfig: {
        bannerVisible: true,
        headerTitle: 'Festivals',
        activeTheme: 'default',
        primaryAccent: themeColor,
        cardRadius: '14px',
        sections: []
      }
    },
    {
      id: 'scr_welcome_003',
      key: 'welcome',
      name: 'Welcome & Onboarding',
      description: 'First time user onboarding and introduction screen.',
      route: '/welcome',
      icon: 'Sparkles',
      category: 'Account',
      status: 'configured',
      version: 1,
      visibilityEnabled: true,
      minAppVersion: '1.0.0',
      capabilities: ['welcome_carousel', 'language_select'],
      layoutConfig: {
        bannerVisible: false,
        activeTheme: 'default',
        primaryAccent: themeColor,
        cardRadius: '14px',
        sections: []
      }
    },
    {
      id: 'scr_login_004',
      key: 'login',
      name: 'Login & Authentication',
      description: 'Sign in to continue creating and sharing designs.',
      route: '/login',
      icon: 'User',
      category: 'Account',
      status: 'configured',
      version: 1,
      visibilityEnabled: true,
      minAppVersion: '1.0.0',
      capabilities: ['email_password_auth', 'remember_me', 'password_recovery'],
      layoutConfig: {
        bannerVisible: false,
        activeTheme: 'default',
        primaryAccent: themeColor,
        cardRadius: '14px',
        sections: []
      }
    }
  ];

  const appBranding = {
    appIconUrl: iconUrl,
    logoUrl: iconUrl,
    preset: plain.preloaderScreen?.appIcon?.preset || '🇮🇳',
    shape: plain.preloaderScreen?.appIcon?.shape || 'rounded_square',
    bgColor: plain.preloaderScreen?.appIcon?.bgColor || 'blue',
  };

  const preloader = {
    primaryColor: themeColor,
    secondaryColor: '#FE8706',
    durationMs: durationMs,
    durationSeconds: durationSec,
    mediaType: plain.preloaderScreen?.mediaType || 'animation',
    videoUrl: plain.preloaderScreen?.videoUrl || '',
    videoMuted: Boolean(plain.preloaderScreen?.videoMuted ?? true),
    videoLoop: Boolean(plain.preloaderScreen?.videoLoop ?? true),
    videoFit: plain.preloaderScreen?.videoFit || 'cover',
    skipButtonEnabled: Boolean(plain.preloaderScreen?.skipButtonEnabled ?? true),
    tagline: plain.preloaderScreen?.tagline || 'તમારા ગામનું પોતાનું ડિજિટલ પોસ્ટર',
    logoUrl: iconUrl,
    appIconUrl: iconUrl,
  };

  const themeMode = plain.globalSettings?.themeMode || 'Light';
  const theme = {
    mode: themeMode,
    primaryAccent: themeColor,
    backgroundColor: themeMode.toLowerCase() === 'dark' ? '#10141E' : '#FFFFFF',
    cardRadius:
      plain.globalSettings?.borderRadius === 'sharp'
        ? '4px'
        : plain.globalSettings?.borderRadius === 'smooth'
          ? '8px'
          : '14px',
    headerStyle: plain.globalSettings?.headerStyle || 'gradient',
  };

  const storedHeroImages = getHeroImages(plain.homeScreen || {});
  const heroImage = storedHeroImages[0] || '';
  const heroSection = {
    visible: isHeroVisible,
    enabled: isHeroVisible,
    badge: noticeText,
    headline: heroTitle,
    subtitle: heroSubtitle,
    imageUrl: heroImage,
    images: storedHeroImages,
    slideIntervalSeconds: plain.homeScreen?.sliderSpeed || 4,
  };

  const fullData = {
    ...plain,
    platform: 'Post Hub Mobile Client',
    schemaVersion: '2.1.0',
    publishedAt: plain.updatedAt || new Date().toISOString(),
    appBranding,
    logoUrl: iconUrl,
    appLogoUrl: iconUrl,
    appIconUrl: iconUrl,
    preloader,
    theme,
    heroSection,
    navigation,
    templates: [],
  };

  return {
    status: true,
    success: true,
    ...fullData,
    data: fullData,
    config: fullData,
  };
}

// UPLOAD app logo / icon from device
router.post('/upload-logo', (req, res) => {
  uploadAppLogo.single('logo')(req, res, async (err) => {
    if (err) {
      return res.status(400).json({ status: false, message: err.message });
    }
    if (!req.file) {
      return res.status(400).json({ status: false, message: 'No logo image file provided' });
    }

    try {
      const normalizedPath = '/uploaded/image/appLogo/' + req.file.filename;

      // Ensure root uploaded directory also receives a copy
      try {
        const rootDir = path.join(__dirname, '..', '..', '..', 'uploaded', 'image', 'appLogo');
        if (!fs.existsSync(rootDir)) {
          fs.mkdirSync(rootDir, { recursive: true });
        }
        fs.copyFileSync(req.file.path, path.join(rootDir, req.file.filename));
      } catch (copyErr) {
        console.warn('Could not mirror app logo to root:', copyErr.message);
      }

      // Also mirror to admin directory so admin portal's logo192, logo512, and logowhite reflect the new logo!
      try {
        const adminDir = path.join(__dirname, '..', '..', '..', 'admin');
        if (fs.existsSync(adminDir)) {
          fs.copyFileSync(req.file.path, path.join(adminDir, 'logo192.png'));
          fs.copyFileSync(req.file.path, path.join(adminDir, 'logo512.png'));
          fs.copyFileSync(req.file.path, path.join(adminDir, 'logowhite.png'));
        }
      } catch (adminCopyErr) {
        console.warn('Could not mirror logo to admin portal:', adminCopyErr.message);
      }

      const config = await AppControl.findOneAndUpdate(
        { key: 'main_config' },
        {
          $set: {
            'preloaderScreen.appIcon.type': 'custom',
            'preloaderScreen.appIcon.url': normalizedPath,
            'globalSettings.appLogo': normalizedPath,
            'homeScreen.logoUrl': normalizedPath,
          },
        },
        { new: true, upsert: true }
      );

      return res.status(200).json({
        status: true,
        message: 'App Logo uploaded successfully!',
        url: normalizedPath,
        data: config,
      });
    } catch (dbErr) {
      return res.status(500).json({ status: false, message: dbErr.message });
    }
  });
});

// UPLOAD home hero announcement image
router.post('/upload-hero-image', verifyToken, async (req, res) => {
  try {
    if (!(await requireAdmin(req, res))) return;

    uploadHeroImage.single('image')(req, res, async (err) => {
      if (err) {
        return res.status(400).json({ status: false, message: err.message });
      }
      if (!req.file) {
        return res.status(400).json({ status: false, message: 'No hero image file provided' });
      }

      try {
        const imageUrl = '/uploaded/image/homeHero/' + req.file.filename;
        const config = await AppControl.findOneAndUpdate(
          { key: 'main_config' },
          {
            $set: {
              'homeScreen.heroImage': imageUrl,
              'homeScreen.heroImages': [imageUrl],
              'homeScreen.slidersEnabled': true,
            },
          },
          { new: true, upsert: true }
        );

        return res.status(200).json({
          status: true,
          message: 'Home hero image uploaded successfully!',
          imageUrl,
          images: [imageUrl],
          data: config,
        });
      } catch (dbErr) {
        return res.status(500).json({ status: false, message: dbErr.message });
      }
    });
  } catch (error) {
    return res.status(500).json({ status: false, message: error.message });
  }
});

router.post('/upload-hero-images', verifyToken, async (req, res) => {
  try {
    if (!(await requireAdmin(req, res))) return;

    uploadHeroImage.array('images', 10)(req, res, async (err) => {
      if (err) {
        return res.status(400).json({ status: false, message: err.message });
      }
      if (!req.files || req.files.length === 0) {
        return res.status(400).json({ status: false, message: 'No hero images provided' });
      }

      try {
        const uploadedImages = req.files.map(
          (file) => '/uploaded/image/homeHero/' + file.filename
        );
        const currentConfig = await AppControl.findOne({ key: 'main_config' });
        const currentImages = getHeroImages(currentConfig?.homeScreen || {});
        const images = [...new Set([...currentImages, ...uploadedImages])];
        const config = await AppControl.findOneAndUpdate(
          { key: 'main_config' },
          {
            $set: {
              'homeScreen.heroImage': images[0] || '',
              'homeScreen.heroImages': images,
              'homeScreen.slidersEnabled': true,
            },
          },
          { new: true, upsert: true }
        );

        return res.status(200).json({
          status: true,
          message: 'Home hero images uploaded successfully!',
          images,
          addedImages: uploadedImages,
          data: formatAppConfigResponse(config),
        });
      } catch (dbErr) {
        return res.status(500).json({ status: false, message: dbErr.message });
      }
    });
  } catch (error) {
    return res.status(500).json({ status: false, message: error.message });
  }
});

router.delete('/hero-image', verifyToken, async (req, res) => {
  try {
    if (!(await requireAdmin(req, res))) return;

    const imageUrl = req.body?.imageUrl;
    if (typeof imageUrl !== 'string' || !imageUrl.trim()) {
      return res.status(400).json({ status: false, message: 'Hero image URL is required' });
    }

    const config = await AppControl.findOne({ key: 'main_config' });
    if (!config) {
      return res.status(404).json({ status: false, message: 'App configuration not found' });
    }

    const currentImages = getHeroImages(config.homeScreen || {});
    if (!currentImages.includes(imageUrl)) {
      return res.status(404).json({ status: false, message: 'Hero image not found' });
    }

    const imagePath = getHeroImageDiskPath(imageUrl);
    if (!imagePath) {
      return res.status(400).json({ status: false, message: 'Invalid hero image path' });
    }

    const images = currentImages.filter((image) => image !== imageUrl);
    const updatedConfig = await AppControl.findOneAndUpdate(
      { key: 'main_config' },
      {
        $set: {
          'homeScreen.heroImage': images[0] || '',
          'homeScreen.heroImages': images,
          'homeScreen.slidersEnabled': images.length > 0,
        },
      },
      { new: true }
    );

    try {
      await fs.promises.unlink(imagePath);
    } catch (error) {
      if (error.code !== 'ENOENT') {
        return res.status(500).json({ status: false, message: error.message });
      }
    }

    return res.status(200).json({
      status: true,
      message: 'Hero image removed successfully!',
      images,
      data: formatAppConfigResponse(updatedConfig),
    });
  } catch (error) {
    return res.status(500).json({ status: false, message: error.message });
  }
});

router.put(
  '/upload-video/chunks/:uploadId/:index',
  verifyToken,
  requireAdminAccess,
  express.raw({ type: 'application/octet-stream', limit: PRELOADER_VIDEO_CHUNK_SIZE }),
  async (req, res) => {
    const uploadId = req.params.uploadId;
    const index = Number(req.params.index);
    const totalChunks = Number(req.query.totalChunks);
    const chunk = req.body;

    if (
      !VIDEO_UPLOAD_ID_PATTERN.test(uploadId) ||
      !Number.isInteger(index) ||
      !Number.isInteger(totalChunks) ||
      totalChunks < 1 ||
      totalChunks > MAX_PRELOADER_VIDEO_CHUNKS ||
      index < 0 ||
      index >= totalChunks ||
      !Buffer.isBuffer(chunk) ||
      chunk.length === 0 ||
      chunk.length > PRELOADER_VIDEO_CHUNK_SIZE ||
      (index < totalChunks - 1 && chunk.length !== PRELOADER_VIDEO_CHUNK_SIZE)
    ) {
      return res.status(400).json({ status: false, message: 'Invalid video upload chunk' });
    }

    const chunkDirectory = getVideoChunkDirectory(req.userId, uploadId);
    const chunkPath = path.join(chunkDirectory, `${index}.part`);
    try {
      await fs.promises.mkdir(chunkDirectory, { recursive: true, mode: 0o700 });
      await fs.promises.writeFile(chunkPath, chunk, { flag: 'wx', mode: 0o600 });
      return res.status(200).json({ status: true });
    } catch (error) {
      if (error.code === 'EEXIST') {
        try {
          const existingChunk = await fs.promises.readFile(chunkPath);
          if (existingChunk.equals(chunk)) {
            return res.status(200).json({ status: true });
          }
        } catch (readError) {
          return res.status(500).json({ status: false, message: readError.message });
        }
        return res.status(409).json({ status: false, message: 'Video upload chunk already received' });
      }
      return res.status(500).json({ status: false, message: error.message });
    }
  }
);

router.delete('/upload-video/chunks/:uploadId', verifyToken, requireAdminAccess, async (req, res) => {
  const { uploadId } = req.params;
  if (!VIDEO_UPLOAD_ID_PATTERN.test(uploadId)) {
    return res.status(400).json({ status: false, message: 'Invalid video upload ID' });
  }

  try {
    await fs.promises.rm(getVideoChunkDirectory(req.userId, uploadId), { recursive: true, force: true });
    return res.status(200).json({ status: true });
  } catch (error) {
    return res.status(500).json({ status: false, message: error.message });
  }
});

router.post('/upload-video/complete', verifyToken, requireAdminAccess, async (req, res) => {

  const { uploadId, totalChunks, filename: originalFilename } = req.body || {};
  const chunks = Number(totalChunks);
  const extension = typeof originalFilename === 'string'
    ? path.extname(originalFilename).toLowerCase()
    : '';
  const allowedExtensions = ['.mp4', '.webm', '.mov', '.mkv'];

  if (
    typeof uploadId !== 'string' ||
    !VIDEO_UPLOAD_ID_PATTERN.test(uploadId) ||
    !Number.isInteger(chunks) ||
    chunks < 1 ||
    chunks > MAX_PRELOADER_VIDEO_CHUNKS ||
    !allowedExtensions.includes(extension)
  ) {
    return res.status(400).json({ status: false, message: 'Invalid video upload details' });
  }

  const chunkDirectory = getVideoChunkDirectory(req.userId, uploadId);
  const chunkPaths = [];
  let totalBytes = 0;
  let videoPath;
  try {
    for (let index = 0; index < chunks; index += 1) {
      const chunkPath = path.join(chunkDirectory, `${index}.part`);
      let chunkStat;
      try {
        chunkStat = await fs.promises.stat(chunkPath);
      } catch (error) {
        if (error.code === 'ENOENT') {
          return res.status(400).json({ status: false, message: `Video upload chunk ${index + 1} is missing` });
        }
        throw error;
      }

      const expectedSize = index < chunks - 1
        ? PRELOADER_VIDEO_CHUNK_SIZE
        : chunkStat.size;
      if (
        !chunkStat.isFile() ||
        chunkStat.size === 0 ||
        chunkStat.size > PRELOADER_VIDEO_CHUNK_SIZE ||
        chunkStat.size !== expectedSize
      ) {
        return res.status(400).json({ status: false, message: `Video upload chunk ${index + 1} is invalid` });
      }
      totalBytes += chunkStat.size;
      chunkPaths.push(chunkPath);
    }

    if (totalBytes > MAX_PRELOADER_VIDEO_SIZE) {
      return res.status(413).json({ status: false, message: 'Video exceeds the 50 MB limit' });
    }

    const videoDirectory = path.join(__dirname, '..', '..', 'uploaded', 'video', 'preloader');
    await fs.promises.mkdir(videoDirectory, { recursive: true });
    const storedFilename = `preloader_${Date.now()}_${crypto.randomBytes(6).toString('hex')}${extension}`;
    videoPath = path.join(videoDirectory, storedFilename);
    const output = await fs.promises.open(videoPath, 'wx');

    try {
      for (const chunkPath of chunkPaths) {
        await output.writeFile(await fs.promises.readFile(chunkPath));
      }
    } finally {
      await output.close();
    }

    const videoUrl = `/uploaded/video/preloader/${storedFilename}`;
    const config = await AppControl.findOneAndUpdate(
      { key: 'main_config' },
      {
        $set: {
          'preloaderScreen.mediaType': 'video',
          'preloaderScreen.videoUrl': videoUrl,
        },
      },
      { new: true, upsert: true }
    );

    fs.promises.rm(chunkDirectory, { recursive: true, force: true }).catch((error) => {
      console.error('Failed to clean up completed preloader video chunks:', error);
    });

    return res.status(200).json({
      status: true,
      message: 'Preloader video uploaded successfully!',
      videoUrl,
      data: config,
    });
  } catch (error) {
    if (videoPath) {
      try {
        await fs.promises.unlink(videoPath);
      } catch (cleanupError) {
        if (cleanupError.code !== 'ENOENT') {
          console.error('Failed to remove incomplete preloader video:', cleanupError);
        }
      }
    }
    return res.status(500).json({ status: false, message: error.message });
  }
});

// UPLOAD preloader video
router.post('/upload-video', (req, res) => {
  uploadPreloaderVideo.single('video')(req, res, async (err) => {
    if (err) {
      return res.status(400).json({ status: false, message: err.message });
    }
    if (!req.file) {
      return res.status(400).json({ status: false, message: 'No video file provided' });
    }

    try {
      const normalizedPath = '/' + req.file.path.replace(/\\/g, '/');
      const config = await AppControl.findOneAndUpdate(
        { key: 'main_config' },
        {
          $set: {
            'preloaderScreen.mediaType': 'video',
            'preloaderScreen.videoUrl': normalizedPath,
          },
        },
        { new: true, upsert: true }
      );

      return res.status(200).json({
        status: true,
        message: 'Preloader video uploaded successfully!',
        videoUrl: normalizedPath,
        data: config,
      });
    } catch (dbErr) {
      return res.status(500).json({ status: false, message: dbErr.message });
    }
  });
});

router.get('/user-form', async (req, res) => {
  try {
    let config = await AppControl.findOne({ key: 'main_config' }).select('userForm').lean();
    if (!config) {
      config = await AppControl.create({ key: 'main_config' });
    }
    return res.status(200).json({
      status: true,
      data: formatUserFormResponse(config.userForm || { enabled: false, categoryLabel: '', fields: [], categories: [] }),
    });
  } catch (error) {
    return res.status(500).json({ status: false, message: error.message });
  }
});

router.put('/user-form', verifyToken, requireAdminAccess, async (req, res) => {
  const { value, error } = validateUserForm(req.body && (req.body.userForm || req.body));
  if (error) return res.status(400).json({ status: false, message: error });

  try {
    const config = await AppControl.findOneAndUpdate(
      { key: 'main_config' },
      { $set: { userForm: value } },
      { new: true, upsert: true }
    ).select('userForm');
    const userForm = config.userForm.toObject ? config.userForm.toObject() : config.userForm;
    return res.status(200).json({
      status: true,
      message: 'User registration form saved.',
      data: formatUserFormResponse(userForm),
    });
  } catch (error) {
    return res.status(500).json({ status: false, message: error.message });
  }
});

// GET active app control configuration
router.get('/', async (req, res) => {
  try {
    let config = await AppControl.findOne({ key: 'main_config' });
    if (!config) {
      config = await AppControl.create({ key: 'main_config' });
    }
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', '*');
    return res.status(200).json(formatAppConfigResponse(config));
  } catch (err) {
    return res.status(500).json({ status: false, message: err.message });
  }
});

// Also support direct /config subpath
router.get('/config', async (req, res) => {
  try {
    let config = await AppControl.findOne({ key: 'main_config' });
    if (!config) {
      config = await AppControl.create({ key: 'main_config' });
    }
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', '*');
    return res.status(200).json(formatAppConfigResponse(config));
  } catch (err) {
    return res.status(500).json({ status: false, message: err.message });
  }
});

// UPDATE app control configuration
router.post('/', async (req, res) => {
  try {
    const updateData = req.body || {};
    delete updateData._id;
    delete updateData.key;
    delete updateData.userForm;

    const config = await AppControl.findOneAndUpdate(
      { key: 'main_config' },
      { $set: updateData },
      { new: true, upsert: true }
    );

    return res.status(200).json({
      status: true,
      message: 'App screen configuration updated successfully!',
      data: formatAppConfigResponse(config),
    });
  } catch (err) {
    return res.status(500).json({ status: false, message: err.message });
  }
});

// RESET to defaults
router.post('/reset', async (req, res) => {
  try {
    const savedUserForm = await AppControl.findOne({ key: 'main_config' }).select('userForm').lean();
    await AppControl.deleteOne({ key: 'main_config' });
    const config = await AppControl.create({
      key: 'main_config',
      userForm: savedUserForm && savedUserForm.userForm
        ? savedUserForm.userForm
        : { enabled: false, fields: [], categories: [] },
    });
    return res.status(200).json({
      status: true,
      message: 'Configuration reset to defaults!',
      data: formatAppConfigResponse(config),
    });
  } catch (err) {
    return res.status(500).json({ status: false, message: err.message });
  }
});

module.exports = router;
