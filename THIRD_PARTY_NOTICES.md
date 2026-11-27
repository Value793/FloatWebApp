# Third-party notices

## TrollSpeed

Source: https://github.com/Lessica/TrollSpeed
Reference commit: a609be260c8261ead36509c3bc4ded8479da9c40

The Overlay private headers and event/bootstrap structure are derived from TrollSpeed.
The event fetcher, root application, helper/bootstrap, window hosting and touch files
have been modified for FloatWeb's website window and settings sharing.

MIT License

Copyright (c) 2023 Lessica

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## KIF

Source: https://github.com/kif-framework/KIF
License source: https://raw.githubusercontent.com/kif-framework/KIF/master/LICENSE

KIF
Copyright 2011-2016 Square, Inc.
A full list of contributors is available at https://github.com/square/KIF/contributors

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.

A copy of the full Apache-2.0 license accompanies this notice as LICENSE-KIF.txt.

Modified files derived from KIF/FakeTouch through TrollSpeed:
- FloatWebApp/Overlay/KIF/IOHIDEvent+KIF.m: resolve IOKit SPI at runtime, check allocation.
- FloatWebApp/Overlay/KIF/UITouch-KIFAdditions.m: guard unavailable HID objects.
- FloatWebApp/Overlay/core/TSEventFetcher.mm: replace eager touch allocation with a lazy active-touch map.

The original per-file authorship and copyright notices are preserved.
