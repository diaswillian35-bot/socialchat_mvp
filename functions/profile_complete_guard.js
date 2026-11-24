"use strict";

function isProfileCompleteData(data) {
  return !!(data && data.profileComplete === true);
}

function assertProfileCompleteData(data, { httpsError }) {
  if (!isProfileCompleteData(data)) {
    throw httpsError("failed-precondition", "Complete your profile to continue.", {
      code: "profile_incomplete",
    });
  }
  return data;
}

module.exports = {
  isProfileCompleteData,
  assertProfileCompleteData,
};
