P="-clonedSourcePackagesDirPath $OUT/packages -packageCachePath $OUT/package-cache"
rm -rf $OUT/one; mkdir -p $OUT/one
xcodebuild build-for-testing -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug -destination id=$PHONE -derivedDataPath $DD ${=P} CODE_SIGNING_ALLOWED=NO > $OUT/app.log 2>&1; echo "APP $?"
[ -f qa/certs/localhost.crt ] || bash scripts/make-qa-certificate.sh > $OUT/one/cert.log 2>&1; ls qa/certs
B=$(find $OUT/spm -name ironroad-qa-server -type f -perm +111 | head -1)
TYPE=$(xcrun simctl list devices -j | python3 -c "import json,sys;print([d['deviceTypeIdentifier']+' '+r for r,l in json.load(sys.stdin)['devices'].items() for d in l if d['udid']=='$PHONE'][0])")
one() { local ID=$(xcrun simctl create "sh-train-all $1" ${=TYPE}); xcrun simctl bootstatus $ID -b >/dev/null 2>&1
  [ $1 = run ] && xcrun simctl location $ID start --speed=4 --interval=1 0.001,0.001 0.05,0.001 >/dev/null
  $HOME/.local/bin/python3.13 tools/qa/check_train.py phone --simulator $ID --derived-data $DD --server $B --certificate qa/certs/localhost.crt --key qa/certs/localhost.key --packages $OUT/packages --routine r-legs-a ${@:3} --test $2 --output-prefix $OUT/one/$1 > $OUT/one/$1.out 2>&1; echo "$1 $?"
  xcrun simctl shutdown $ID; xcrun simctl delete $ID }
one lift IronroadJourneyTests/testALiftFromStartToPaid &
one run TrainRunTests/testARealRunIsKeptAndPaid &
one panel IronroadTrainPanelTests/testLogSetWithTheAppClosed --panel &
wait
xcodebuild test-without-building -project Ironroad.xcodeproj -scheme Ironroad -derivedDataPath $DD ${=P} -destination id=$PHONE -resultBundlePath $OUT/one/phone.xcresult -only-testing:IronroadUITests/TrainRunTests/testARunFromTheTileToTheChest > $OUT/one/phone.log 2>&1; echo "PHONE $?"
for f in $OUT/one/*.log; do echo "== ${f:t}"; grep -aE "error:|Test Case.*(passed|failed)" $f | sed 's#/Volumes[^ ]*/##' | cut -c1-280 | sort -u | head -14; done
for f in $OUT/one/{lift,run,panel}.out; do echo "-- ${f:t}"; tail -n 5 $f | cut -c1-260; done
for x in $OUT/one/*.xcresult; do xcrun xcresulttool export attachments --path $x --output-path ${x:r}-photos >/dev/null 2>&1; done
