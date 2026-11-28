const safeLabel = /^[a-z0-9][a-z0-9._-]{0,40}$/;
const platforms = new Set(['linux/amd64', 'linux/arm64']);
export const themes = ['violet', 'cyan', 'amber'];

export function isSafeLabel(value) {
  return safeLabel.test(value);
}

export function buildCommand({ tag, edition, platform, theme }) {
  if (!isSafeLabel(tag) || !isSafeLabel(edition)) {
    throw new Error('Tag and edition must contain only lowercase letters, digits, dots, underscores or hyphens.');
  }
  if (!platforms.has(platform) || !themes.includes(theme)) {
    throw new Error('Choose a supported platform and theme.');
  }

  return `az acr build --registry $acr --image az104/build-studio:${tag} --file Dockerfile --platform ${platform} --build-arg LAB_EDITION=${edition} --build-arg LAB_THEME=${theme} .`;
}
