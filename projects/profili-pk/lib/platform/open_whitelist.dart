// Что программа вообще может открыть по просьбе пользователя: два белых списка.

/// Страницы настроек Windows (ms-settings:).
const allowedSettingsPages = {
  'ms-settings:notifications',
  'ms-settings:quiethours',
  'ms-settings:gaming-gamemode',
  'ms-settings:gaming-gamedvr',
  'ms-settings:display-advancedgraphics',
  'ms-settings:display-advanced',
  'ms-settings:storagesense',
};

/// Сайты производителей видеокарт (только эти https-адреса).
const nvidiaDriversUrl = 'https://www.nvidia.com/ru-ru/geforce/drivers/';
const amdDriversUrl = 'https://www.amd.com/ru/support/download/drivers.html';
const intelDriversUrl = 'https://www.intel.com/content/www/us/en/download-center/home.html';

const allowedWebPages = {nvidiaDriversUrl, amdDriversUrl, intelDriversUrl};

bool isAllowedSettingsPage(String uri) => allowedSettingsPages.contains(uri);

bool isAllowedWebPage(String url) => allowedWebPages.contains(url);
