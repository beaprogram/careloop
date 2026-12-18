// Adds the toBeAccessible() matcher (axe-core rules) to every Jest test.
import { registerSa11yMatcher } from "@sa11y/jest";

registerSa11yMatcher();

// jsdom has no canvas. axe-core asks for one in a few checks; returning null makes it skip them
// quietly instead of logging "Not implemented". Colour contrast is therefore not checked in Jest.
// eslint-disable-next-line no-undef
HTMLCanvasElement.prototype.getContext = () => null;
